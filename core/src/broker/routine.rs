//! An AI may suggest a routine. The person reads all of it on a card, and only their yes makes one. There is
//! no tool that changes, starts or removes a routine, or that gives one a site later.

use super::wish::{Undo, own_step};
use super::*;
use crate::routines::RoutinePlan;
use crate::say::{say, step};

impl ChatState {
    pub fn may_make_routines(&self) -> bool {
        self.shared.common.settings().routines_on && !lock(&self.gate).is_routine()
    }

    pub(super) async fn make_routine(self: &Arc<Self>, plan: RoutinePlan) -> Reply {
        if !self.shared.common.settings().routines_on {
            return Reply::error("Routines are turned off in Settings. Only the person can turn them on.");
        }
        let plan = match plan.checked() {
            Ok(plan) => plan,
            Err(why) => return Reply::mistake(why),
        };
        let mut step = own_step(
            StepKind::Create,
            step!("Making the routine {name}", "Made the routine {name}", "Could not make the routine {name}", name = tools::clip(&plan.title, 60)),
        );
        let sites = if plan.sites.is_empty() { say!("It may open no websites") } else { say!("Only on {sites}", sites = plan.sites.join(", ")) };
        let details = vec![plan.title.clone(), self.shared.routines.when_words(&plan), sites, say!("Task: {task}", task = plan.task)];
        let card = Card { title: say!("Make this routine?"), details, ..Default::default() };
        if let Err(no) = self.may(&mut step, Level::Selancar, vec![Need::Review], card).await {
            return no;
        }
        if !self.shared.common.settings().routines_on {
            return self.did(step, Err("Routines were turned off meanwhile.".into()), None);
        }
        let made = self.shared.routines.add(plan);
        let undo = made.as_ref().ok().map(|r| Undo::RoutineMade { id: r.id.clone() });
        let made = made.map(|routine| {
            format!(
                "The routine is made. It runs: {}. It only opens and reads pages. The person finds it on the Routines page, where they can change it, choose connectors, or let it press buttons.",
                self.shared.routines.when_words(&routine.plan)
            )
        });
        self.did(step, made, undo)
    }
}
