// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/task_clock.h"

#include <string>
#include <utility>

#include "base/pending_task.h"
#include "base/task/current_thread.h"

namespace selancar {

namespace {

// Shorter tasks cannot hold up a frame, and there are very many of them.
constexpr base::TimeDelta kShortest = base::Microseconds(500);

}  // namespace

TaskClock::TaskClock() = default;
TaskClock::~TaskClock() = default;

void TaskClock::Record(bool on) {
  if (on == is_on_) {
    return;
  }
  is_on_ = on;
  running_.clear();
  if (on) {
    base::CurrentThread::Get()->AddTaskObserver(this);
  } else {
    base::CurrentThread::Get()->RemoveTaskObserver(this);
  }
}

void TaskClock::Visit(SelancarTaskVisitor visitor, void* context) {
  for (const Entry& entry : std::exchange(entries_, {})) {
    const std::string origin = std::string(entry.function ? entry.function : "unknown") + " (" +
                               (entry.file ? entry.file : "unknown") + ")";
    const SelancarTask task = {
        .start = (entry.start - base::TimeTicks()).InSecondsF(),
        .seconds = entry.length.InSecondsF(),
        .origin = origin.c_str(),
    };
    visitor(context, &task);
  }
}

void TaskClock::WillProcessTask(const base::PendingTask& task, bool was_blocked_or_low_priority) {
  running_.push_back(base::TimeTicks::Now());
}

void TaskClock::DidProcessTask(const base::PendingTask& task) {
  // Recording can begin inside a task, whose start was not seen.
  if (running_.empty()) {
    return;
  }
  const base::TimeTicks start = running_.back();
  running_.pop_back();
  const base::TimeDelta length = base::TimeTicks::Now() - start;
  if (running_.empty() && length >= kShortest) {
    entries_.push_back(
        {start, length, task.posted_from.function_name(), task.posted_from.file_name()});
  }
}

}  // namespace selancar
