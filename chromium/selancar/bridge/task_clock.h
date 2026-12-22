// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_TASK_CLOCK_H_
#define SELANCAR_BRIDGE_TASK_CLOCK_H_

#include <vector>

#include "base/task/task_observer.h"
#include "base/time/time.h"
#include "selancar/public/selancar_bridge.h"

namespace selancar {

// Development tool: how long each of Chromium's tasks keeps the main thread, which it shares with the
// interface, and where the task came from. Costs nothing while it is off.
class TaskClock : public base::TaskObserver {
 public:
  TaskClock();
  ~TaskClock() override;

  void Record(bool on);
  // Hands over what was recorded and forgets it.
  void Visit(SelancarTaskVisitor visitor, void* context);

 private:
  struct Entry {
    base::TimeTicks start;
    base::TimeDelta length;
    // Both live as long as the program.
    const char* function;
    const char* file;
  };

  // base::TaskObserver:
  void WillProcessTask(const base::PendingTask& task, bool was_blocked_or_low_priority) override;
  void DidProcessTask(const base::PendingTask& task) override;

  bool is_on_ = false;
  // A task can run others inside itself. Only the outermost is written down.
  std::vector<base::TimeTicks> running_;
  std::vector<Entry> entries_;
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_TASK_CLOCK_H_
