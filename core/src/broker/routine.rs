//! An AI may suggest a routine. The person reads all of it on a card, and only their yes makes one. There is
//! no tool that changes, starts or removes a routine, or that gives one a site later.

use super::*;
use crate::routines::RoutinePlan;

impl ChatState {
    pub fn may_make_routines(&self) -> bool {
        let settings = lock(&self.shared.settings);
        settings.routines_on && !lock(&self.gate).is_routine()
    }

    pub(super) async fn make_routine(self: &Arc<Self>, plan: RoutinePlan) -> Reply {
        if !lock(&self.shared.settings).routines_on {
            return Reply::error("Routines are turned off in Settings. Only the person can turn them on.");
        }
        let plan = match plan.checked() {
            Ok(plan) => plan,
            Err(why) => return Reply::mistake(why),
        };
        let mut needs = vec![Need::Review];
        if let Some(fence) = lock(&self.gate).fence.as_ref() {
            needs.push(Need::Never(fence.words()));
        }
        let check = Check { level: Level::Selancar, needs };
        let mut step = Step {
            id: random_id(12),
            kind: StepKind::Create,
            title: format!("Made the routine {}", tools::clip(&plan.title, 60)),
            url: None,
            page_title: None,
            site: None,
            state: StepState::WaitingForPerson,
            before: None,
            after: None,
            important: false,
            can_undo: false,
            started_at: now(),
            ended_at: None,
        };
        let refused = |step: &mut Step| {
            (step.state, step.ended_at) = (StepState::NotAllowed, Some(now()));
            self.put_step(step);
            self.save();
        };
        let verdict = lock(&self.gate).check(&check, &self.shared.rules(), &[], now());
        match verdict {
            Verdict::Deny(why) => {
                refused(&mut step);
                return Reply::error(why);
            }
            Verdict::Ask { needs, choices } => {
                self.put_step(&step);
                let sites = if plan.sites.is_empty() { "It may open no websites".to_owned() } else { format!("Only on {}", plan.sites.join(", ")) };
                let details = vec![plan.title.clone(), plan.when_words(), sites, format!("Task: {}", plan.task)];
                let card = Card { title: "Make this routine?".into(), details, site: None, tab: None, by_page: false };
                if !self.ask_card(card, &needs, choices).await {
                    refused(&mut step);
                    return Reply::error(SAID_NO);
                }
            }
            // It never comes to that, since a review always asks.
            Verdict::Allow => return Reply::error(SAID_NO),
        }
        if !lock(&self.shared.settings).routines_on {
            refused(&mut step);
            return Reply::error("Routines were turned off meanwhile.");
        }
        let made = self.shared.routines.add(plan);
        step.ended_at = Some(now());
        step.state = match &made {
            Ok(_) => StepState::Done,
            Err(reason) => StepState::Failed { reason: reason.clone() },
        };
        self.put_step(&step);
        self.save();
        match made {
            Err(why) => Reply::error(why),
            Ok(routine) => Reply {
                text: format!(
                    "The routine is made. It runs: {}. It only opens and reads pages. The person finds it on the Routines page, where they can change it, choose connectors, or let it press buttons.",
                    routine.plan.when_words()
                ),
                ..Default::default()
            },
        }
    }
}
