// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/downloads.h"

#include <algorithm>
#include <set>
#include <utility>

#include "base/functional/bind.h"
#include "base/functional/callback_helpers.h"
#include "base/strings/string_split.h"
#include "base/strings/utf_string_conversions.h"
#include "base/task/single_thread_task_runner.h"
#include "base/time/time.h"
#include "chrome/browser/download/download_item_model.h"
#include "chrome/browser/download/download_prefs.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/common/pref_names.h"
#include "components/download/public/common/download_danger_type.h"
#include "components/download/public/common/download_item.h"
#include "components/prefs/pref_service.h"
#include "components/sessions/content/session_tab_helper.h"
#include "content/public/browser/download_item_utils.h"
#include "content/public/browser/download_manager.h"
#include "extensions/browser/extension_util.h"
#include "selancar/bridge/engine.h"
#include "url/gurl.h"

namespace selancar {
namespace {

using download::DownloadItem;

SelancarDownloadDanger DangerOf(const DownloadItem& item) {
  if (item.IsDangerous()) {
    switch (item.GetDangerType()) {
      case download::DOWNLOAD_DANGER_TYPE_DANGEROUS_URL:
      case download::DOWNLOAD_DANGER_TYPE_DANGEROUS_CONTENT:
      case download::DOWNLOAD_DANGER_TYPE_DANGEROUS_HOST:
      case download::DOWNLOAD_DANGER_TYPE_DANGEROUS_ACCOUNT_COMPROMISE:
      case download::DOWNLOAD_DANGER_TYPE_POTENTIALLY_UNWANTED:
        return SELANCAR_DOWNLOAD_HARMFUL;
      default:
        return SELANCAR_DOWNLOAD_UNUSUAL;
    }
  }
  return item.IsInsecure() ? SELANCAR_DOWNLOAD_INSECURE : SELANCAR_DOWNLOAD_SAFE;
}

SelancarDownloadState StateOf(const DownloadItem& item) {
  switch (item.GetState()) {
    case DownloadItem::COMPLETE:
      return SELANCAR_DOWNLOAD_DONE;
    case DownloadItem::CANCELLED:
      return SELANCAR_DOWNLOAD_CANCELLED;
    case DownloadItem::INTERRUPTED:
      return SELANCAR_DOWNLOAD_FAILED;
    default:
      return item.IsPaused() ? SELANCAR_DOWNLOAD_PAUSED : SELANCAR_DOWNLOAD_RUNNING;
  }
}

void Stop(DownloadItem& item) {
  if (item.GetState() != DownloadItem::COMPLETE) {
    item.Cancel(/*user_cancel=*/true);
  }
}

}  // namespace

Downloads::Downloads() = default;
Downloads::~Downloads() = default;

void Downloads::Watch(Profile* profile, SelancarProfileID id) {
  std::erase_if(watched_, [](const Watched& one) { return !one.notifier->GetManager(); });
  content::DownloadManager* manager = profile->GetDownloadManager();
  if (std::ranges::any_of(watched_,
                          [&](const Watched& one) { return one.notifier->GetManager() == manager; })) {
    return;
  }
  // The profile comes first: the notifier tells about old downloads at once.
  watched_.push_back({.profile = id});
  watched_.back().notifier = std::make_unique<download::AllDownloadItemNotifier>(manager, this);
  ApplyPlace(manager);
}

void Downloads::SetPlace(const base::FilePath& folder, bool asks) {
  folder_ = folder;
  asks_ = asks;
  for (const Watched& one : watched_) {
    if (content::DownloadManager* manager = one.notifier->GetManager()) {
      ApplyPlace(manager);
    }
  }
}

void Downloads::ApplyPlace(content::DownloadManager* manager) {
  if (folder_.empty()) {
    return;
  }
  // A private profile would ask for each file without this.
  PrefService* settings = Profile::FromBrowserContext(manager->GetBrowserContext())->GetPrefs();
  settings->SetFilePath(prefs::kDownloadDefaultDirectory, folder_);
  settings->SetBoolean(prefs::kPromptForDownload, asks_);
}

// Later, because the interface may answer in the middle of the news about a file, and Chromium allows no change then.
void Downloads::Later(uint64_t id, void (*body)(DownloadItem&)) {
  base::SingleThreadTaskRunner::GetCurrentDefault()->PostTask(
      FROM_HERE, base::BindOnce(&Downloads::Do, weak_factory_.GetWeakPtr(), id, body));
}

void Downloads::Do(uint64_t id, void (*body)(DownloadItem&)) {
  if (auto found = known_.find(id); found != known_.end()) {
    body(*found->second.item);
  }
}

void Downloads::Pause(uint64_t id) {
  Later(id, [](DownloadItem& item) { item.Pause(); });
}

void Downloads::Resume(uint64_t id) {
  Later(id, [](DownloadItem& item) {
    if (item.CanResume()) {
      item.Resume(/*user_resume=*/true);
    }
  });
}

void Downloads::Cancel(uint64_t id) {
  Later(id, &Stop);
}

void Downloads::Keep(uint64_t id) {
  Later(id, [](DownloadItem& item) {
    if (!item.IsDone() && item.IsDangerous()) {
      item.ValidateDangerousDownload();
    }
  });
  // On its own, because the first one can have ended it.
  Later(id, [](DownloadItem& item) {
    if (!item.IsDone() && item.IsInsecure()) {
      item.ValidateInsecureDownload();
    }
  });
}

void Downloads::CancelAll() {
  std::vector<uint64_t> ids;
  for (const auto& [id, known] : known_) {
    ids.push_back(id);
  }
  for (uint64_t id : ids) {
    Do(id, &Stop);
  }
}

void Downloads::Forget(Profile* profile, const char* urls, double since) {
  std::set<GURL> list;
  if (urls) {
    for (const auto& url :
         base::SplitString(urls, "\n", base::TRIM_WHITESPACE, base::SPLIT_WANT_NONEMPTY)) {
      list.insert(GURL(url));
    }
  }
  profile->GetDownloadManager()->RemoveDownloadsByURLAndTime(
      base::BindRepeating(
          [](bool all, const std::set<GURL>& list, const GURL& url) { return all || list.contains(url); },
          urls == nullptr, std::move(list)),
      since > 0 ? base::Time::FromSecondsSinceUnixEpoch(since) : base::Time(), base::Time::Max(),
      base::DoNothing());
}

void Downloads::OnDownloadCreated(content::DownloadManager* manager, DownloadItem* item) {
  if (item->GetDownloadCreationType() == DownloadItem::TYPE_HISTORY_IMPORT) {
    // From an earlier run. After a crash half a file can still lie there, and nothing in the interface leads to it.
    if (item->GetState() == DownloadItem::INTERRUPTED) {
      base::SingleThreadTaskRunner::GetCurrentDefault()->PostTask(
          FROM_HERE, base::BindOnce(&Downloads::RemoveLeftover, weak_factory_.GetWeakPtr(), item->GetGuid()));
    }
    return;
  }
  if (item->IsTransient()) {
    return;
  }
  for (const Watched& one : watched_) {
    if (!one.notifier || one.notifier->GetManager() == manager) {
      known_[++last_id_] = {.item = item, .profile = one.profile};
      return;
    }
  }
}

void Downloads::RemoveLeftover(const std::string& guid) {
  for (const Watched& one : watched_) {
    content::DownloadManager* manager = one.notifier->GetManager();
    if (DownloadItem* item = manager ? manager->GetDownloadByGuid(guid) : nullptr) {
      return item->Remove();
    }
  }
}

void Downloads::OnDownloadUpdated(content::DownloadManager*, DownloadItem* item) {
  for (auto& [id, known] : known_) {
    if (known.item == item) {
      return Tell(id, known);
    }
  }
}

void Downloads::Tell(uint64_t id, Known& known) {
  const DownloadItem& item = *known.item;
  if (!known.is_told) {
    // Its place is not chosen, or the person said no to it. Extensions from the store come this way too, and are not
    // files for the person.
    if (item.GetTargetFilePath().empty() || item.GetState() == DownloadItem::CANCELLED ||
        !DownloadItemModel(known.item).ShouldShowInBubble() ||
        extensions::util::IsExtensionDownload(item)) {
      return;
    }
    known.is_told = true;
  }
  Send(id, known, StateOf(item));
}

void Downloads::Send(uint64_t id, Known& known, SelancarDownloadState state) {
  const DownloadItem& item = *known.item;
  known.is_over = state == SELANCAR_DOWNLOAD_DONE || state == SELANCAR_DOWNLOAD_CANCELLED;
  content::WebContents* contents = content::DownloadItemUtils::GetOriginalWebContents(known.item);
  const std::string url = item.GetURL().spec();
  const std::string path = item.GetTargetFilePath().AsUTF8Unsafe();
  const std::string problem = state == SELANCAR_DOWNLOAD_FAILED
                                  ? base::UTF16ToUTF8(DownloadItemModel(known.item).GetStatusText())
                                  : std::string();
  const SelancarDownload news = {
      .id = id,
      .page = contents ? sessions::SessionTabHelper::IdForTab(contents).id() : 0,
      .url = url.c_str(),
      .path = path.c_str(),
      .received = item.GetReceivedBytes(),
      .total = item.GetTotalBytes() > 0 ? item.GetTotalBytes() : -1,
      .state = state,
      .danger = item.IsDone() ? SELANCAR_DOWNLOAD_SAFE : DangerOf(item),
      .can_resume = item.CanResume(),
      .problem = problem.c_str(),
  };
  const SelancarClient& client = Engine::Get().client();
  client.download_changed(client.context, known.profile, &news);
}

void Downloads::OnDownloadRemoved(content::DownloadManager* manager, DownloadItem* item) {
  OnDownloadDestroyed(manager, item);
}

void Downloads::OnDownloadDestroyed(content::DownloadManager*, DownloadItem* item) {
  for (auto found = known_.begin(); found != known_.end(); ++found) {
    if (found->second.item == item) {
      // The last private window can close while its file is on the way.
      if (found->second.is_told && !found->second.is_over) {
        Send(found->first, found->second, SELANCAR_DOWNLOAD_CANCELLED);
      }
      known_.erase(found);
      return;
    }
  }
}

}  // namespace selancar
