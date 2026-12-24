// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_DOWNLOADS_H_
#define SELANCAR_BRIDGE_DOWNLOADS_H_

#include <map>
#include <memory>
#include <string>
#include <vector>

#include "base/files/file_path.h"
#include "base/memory/raw_ptr.h"
#include "base/memory/weak_ptr.h"
#include "components/download/content/public/all_download_item_notifier.h"
#include "selancar/public/selancar_bridge.h"

class Profile;

namespace selancar {

// Tells the interface about files on their way, and does what the person wants with them. Chromium chooses the place by
// its own settings, checks the file and keeps a dangerous one under another name until someone says yes.
class Downloads : public download::AllDownloadItemNotifier::Observer {
 public:
  Downloads();
  ~Downloads() override;

  // Also of a private profile, which has its own. Cheap when it is known already.
  void Watch(Profile* profile, SelancarProfileID id);
  // For all profiles.
  void SetPlace(const base::FilePath& folder, bool asks);

  void Pause(uint64_t id);
  void Resume(uint64_t id);
  // Also deletes what has arrived. Not when the file is complete.
  void Cancel(uint64_t id);
  // The person has seen the warning and wants the file.
  void Keep(uint64_t id);
  // Before the end, so that no half files stay.
  void CancelAll();
  // Out of Chromium's own list. The files stay. `urls` can be null for all of them.
  void Forget(Profile* profile, const char* urls, double since);

  // download::AllDownloadItemNotifier::Observer:
  void OnDownloadCreated(content::DownloadManager* manager, download::DownloadItem* item) override;
  void OnDownloadUpdated(content::DownloadManager* manager, download::DownloadItem* item) override;
  void OnDownloadRemoved(content::DownloadManager* manager, download::DownloadItem* item) override;
  void OnDownloadDestroyed(content::DownloadManager* manager, download::DownloadItem* item) override;

 private:
  struct Known {
    raw_ptr<download::DownloadItem> item = nullptr;
    SelancarProfileID profile = 0;
    bool is_told = false;
    bool is_over = false;
  };
  struct Watched {
    SelancarProfileID profile = 0;
    std::unique_ptr<download::AllDownloadItemNotifier> notifier;
  };

  void Later(uint64_t id, void (*body)(download::DownloadItem&));
  void Do(uint64_t id, void (*body)(download::DownloadItem&));
  void RemoveLeftover(const std::string& guid);
  void Tell(uint64_t id, Known& known);
  void Send(uint64_t id, Known& known, SelancarDownloadState state);
  void ApplyPlace(content::DownloadManager* manager);

  std::vector<Watched> watched_;
  std::map<uint64_t, Known> known_;
  uint64_t last_id_ = 0;
  base::FilePath folder_;
  bool asks_ = false;
  base::WeakPtrFactory<Downloads> weak_factory_{this};
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_DOWNLOADS_H_
