// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/drivers.h"

#include <algorithm>
#include <set>
#include <utility>
#include <vector>

#include "base/functional/bind.h"
#include "base/no_destructor.h"
#include "chrome/browser/profiles/profile.h"
#include "content/public/browser/web_contents.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/page.h"

namespace selancar {

namespace {

struct Driver {
  uint64_t id;
  SelancarPageID page;
  std::string extension;
  base::OnceClosure stop;
};

std::vector<Driver>& All() {
  static base::NoDestructor<std::vector<Driver>> all;
  return *all;
}

// A private window and its profile count as one.
using Stopped = std::pair<SelancarProfileID, std::string>;
std::set<Stopped>& StoppedOnes() {
  static base::NoDestructor<std::set<Stopped>> stopped;
  return *stopped;
}

Stopped KeyOf(content::WebContents* contents, const std::string& extension) {
  Profile* profile = Profile::FromBrowserContext(contents->GetBrowserContext())->GetOriginalProfile();
  return {Engine::Get().ProfileIDOf(profile), extension};
}

void Tell(SelancarPageID page, const std::string& extension, const std::string& name, SelancarDriving state) {
  const SelancarClient& client = Engine::Get().client();
  client.page_driven(client.context, page, extension.c_str(), name.c_str(), state);
}

void Ended(uint64_t id) {
  auto found = std::ranges::find(All(), id, &Driver::id);
  if (found == All().end()) {
    return;
  }
  const Driver driver = std::move(*found);
  All().erase(found);
  // It can hold one page with several connections.
  if (std::ranges::any_of(
          All(), [&](const Driver& one) { return one.page == driver.page && one.extension == driver.extension; })) {
    return;
  }
  Tell(driver.page, driver.extension, std::string(), SELANCAR_DRIVING_ENDED);
}

// Its answer erases it from the list, so the list is not walked meanwhile.
void End(SelancarPageID page, const std::string* extension) {
  std::vector<base::OnceClosure> stops;
  for (Driver& driver : All()) {
    if (driver.page == page && (!extension || driver.extension == *extension) && driver.stop) {
      stops.push_back(std::move(driver.stop));
    }
  }
  for (base::OnceClosure& stop : stops) {
    std::move(stop).Run();
  }
}

}  // namespace

// static
bool Drivers::May(content::WebContents* contents, const std::string& extension, const std::string& name) {
  Page* page = contents ? Engine::Get().Find(contents) : nullptr;
  // A window of Chromium's own, a panel or a worker has no place for the line that says so.
  if (!page || page->is_used_by_ai()) {
    return false;
  }
  if (std::ranges::any_of(All(),
                          [&](const Driver& one) { return one.page == page->id() && one.extension != extension; })) {
    return false;
  }
  if (StoppedOnes().contains(KeyOf(contents, extension))) {
    Tell(page->id(), extension, name, SELANCAR_DRIVING_WANTED);
    return false;
  }
  return true;
}

// static
base::ScopedClosureRunner Drivers::Began(content::WebContents* contents,
                                         const std::string& extension,
                                         const std::string& name,
                                         base::OnceClosure stop) {
  static uint64_t last = 0;
  Page* page = contents ? Engine::Get().Find(contents) : nullptr;
  if (!page) {
    return base::ScopedClosureRunner();
  }
  All().push_back({++last, page->id(), extension, std::move(stop)});
  Tell(page->id(), extension, name, SELANCAR_DRIVING_BEGAN);
  return base::ScopedClosureRunner(base::BindOnce(&Ended, last));
}

// static
bool Drivers::IsDriven(SelancarPageID page) {
  return std::ranges::contains(All(), page, &Driver::page);
}

// static
void Drivers::Stop(SelancarPageID id, const char* extension) {
  Page* page = Engine::Get().Find(id);
  if (!page || !extension) {
    return;
  }
  const std::string name = extension;
  // First, so that it cannot connect again while it hears of the end.
  StoppedOnes().insert(KeyOf(page->contents(), name));
  // Everywhere: whoever stops it does not want to look for its other tabs.
  std::vector<SelancarPageID> pages;
  for (const Driver& driver : All()) {
    if (driver.extension == name) {
      Page* other = Engine::Get().Find(driver.page);
      if (other && KeyOf(other->contents(), name) == KeyOf(page->contents(), name)) {
        pages.push_back(driver.page);
      }
    }
  }
  for (const SelancarPageID one : pages) {
    End(one, &name);
  }
}

// static
void Drivers::Allow(SelancarPageID id, const char* extension) {
  if (Page* page = Engine::Get().Find(id); page && extension) {
    StoppedOnes().erase(KeyOf(page->contents(), extension));
  }
}

// static
void Drivers::Forget(SelancarPageID page) {
  End(page, nullptr);
}

}  // namespace selancar
