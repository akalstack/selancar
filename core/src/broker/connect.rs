//! Tools of connectors, on the same way as everything else: gate, card, step, and results marked as text
//! from outside.

use super::*;
use crate::a2ui::Maker;
use crate::connectors::{self, Connector, ConnectorPlace, ConnectorTool};
use crate::gate::ToolNeed;
use crate::say::say;

impl ChatState {
    /// The connectors the person chose for this chat, as they are now. While a skill of the person runs, only its own.
    pub fn connectors(&self) -> Vec<Connector> {
        let only = lock(&self.gate).fence.as_ref().and_then(|f| f.connectors.clone());
        self.chosen_connectors().into_iter().filter(|c| only.as_ref().is_none_or(|ids| ids.contains(&c.id))).collect()
    }

    fn chosen_connectors(&self) -> Vec<Connector> {
        let settings = lock(&self.shared.settings);
        if !self.shared.common.settings().connectors_on {
            return vec![];
        }
        let chosen = &lock(&self.record).connectors;
        settings.connectors.iter().filter(|c| chosen.contains(&c.id)).cloned().collect()
    }

    fn connector(&self, name: &str) -> Result<Connector, Reply> {
        let mine = self.connectors();
        let is_named = |c: &&Connector| c.name.eq_ignore_ascii_case(name.trim());
        let found = mine.iter().find(is_named).cloned();
        if found.is_none() && self.chosen_connectors().iter().any(|c| is_named(&c)) {
            // The chat has it, and the skill does not.
            return Err(Reply::error(lock(&self.gate).fence.as_ref().map(|f| f.words()).unwrap_or_default()));
        }
        found.ok_or_else(|| {
            let names: Vec<_> = mine.iter().map(|c| c.name.as_str()).collect();
            Reply::mistake(match names.is_empty() {
                true => "This chat has no connectors. The person can choose them with the + button.".to_owned(),
                false => format!("This chat has no connector with that name. It has: {}.", names.join(", ")),
            })
        })
    }

    /// Refuses before a server is even started, where no answer could change it.
    fn never(&self, needs: Vec<Need>) -> Option<Reply> {
        let gate = lock(&self.gate);
        let mut check = Check { level: Level::Act, needs };
        check.needs.retain(|n| matches!(n, Need::Never(_)));
        match gate.check(&check, &self.shared.rules(), &[], now()) {
            Verdict::Deny(why) => Some(Reply::error(why)),
            _ => None,
        }
    }

    pub(super) async fn connector_tools(self: &Arc<Self>, name: &str, query: &str) -> Reply {
        let connector = match self.connector(name) {
            Ok(connector) => connector,
            Err(reply) => return reply,
        };
        if let Some(no) = self.never(vec![]) {
            return no;
        }
        self.status(Status::Reading { site: Some(connector.name.clone()) });
        match self.shared.connectors.tools(&connector, false).await {
            Err(trouble) => Reply::error(trouble.text),
            Ok(tools) => {
                // Descriptions are written by the server, so they can carry orders like a page can.
                lock(&self.gate).memory.read_a_page = true;
                let room = (self.part_chars.load(Ordering::Relaxed) as usize).max(1_500);
                Reply { text: tools::untrusted(&connector.place_name(), &connectors::describe(&tools, query, room)), ..Default::default() }
            }
        }
    }

    pub(super) async fn use_connector(self: &Arc<Self>, name: &str, tool: &str, arguments: Value) -> Reply {
        let connector = match self.connector(name) {
            Ok(connector) => connector,
            Err(reply) => return reply,
        };
        if let Some(no) = self.never(vec![]) {
            return no;
        }
        self.status(Status::Acting { site: Some(connector.name.clone()) });
        let tools = match self.shared.connectors.tools(&connector, false).await {
            Ok(tools) => tools,
            Err(trouble) => return Reply::error(trouble.text),
        };
        let Some(tool) = tools.into_iter().find(|t| t.name == tool) else {
            return Reply::mistake(format!("{} has no tool with that name. Look at its tools first.", connector.name));
        };
        // One the person has not seen like this counts as unknown, whatever it says about itself.
        let is_known = connector.tools.contains(&tool);
        let place = connector.place_name();
        let need = ToolNeed::of(&connector.name, &tool, is_known);
        let check = {
            let gate = lock(&self.gate);
            let mut needs = vec![need.need()];
            if gate.has_other_private(&place) {
                needs.push(Need::Leave(place.clone()));
            }
            Check { level: Level::Act, needs }
        };

        let mut step = connector_step(&connector, &tool);
        step.important = gate::is_important(&check.needs);
        let verdict = lock(&self.gate).check(&check, &self.shared.rules(), &[], now());
        let refused = |step: &mut Step| {
            step.state = StepState::NotAllowed;
            step.ended_at = Some(now());
            self.put_step(step);
            self.save();
        };
        match verdict {
            Verdict::Deny(why) => {
                refused(&mut step);
                return Reply::error(why);
            }
            Verdict::Ask { needs, choices } => {
                step.state = StepState::WaitingForPerson;
                self.put_step(&step);
                let (title, _) = gate::question(None, &Facts::default(), &needs);
                let mut details = vec![format!("{}: {}", connector.name, if tool.title.is_empty() { &tool.name } else { &tool.title })];
                if !is_known {
                    details.push(say!("You have not seen this tool like this before."));
                }
                details.extend(tools::shown_arguments(&arguments));
                if needs.iter().any(|n| matches!(n, Need::Leave(_))) && !matches!(gate::main_need(&needs), Some(Need::Leave(_))) {
                    // The person sees both ends, such as from a chat into a ticket.
                    let from = lock(&self.gate).private_places(&place).join(", ");
                    details.push(say!("This task has read private things in {from}, and this goes to {connector}.", from = from, connector = connector.name));
                }
                if self.ask_card(Card { title, details, connector: Some(connector.id.clone()), ..Default::default() }, &needs, choices).await != Decision::Yes {
                    refused(&mut step);
                    return Reply::error(SAID_NO);
                }
                // The card may have been open for long.
                if let Some(no) = self.never(vec![]).or_else(|| self.connector(name).err()) {
                    refused(&mut step);
                    return no;
                }
            }
            Verdict::Allow => {}
        }

        step.state = StepState::Running;
        self.put_step(&step);
        self.status(Status::Acting { site: Some(connector.name.clone()) });
        let result = self.shared.connectors.call(&connector, &tool, &arguments).await;
        {
            // Also after an error: what was sent is there, and the words of the error are the server's.
            let mut gate = lock(&self.gate);
            gate.memory.read_a_page = true;
            gate.memory.private_sources.insert(place.clone());
        }
        step.ended_at = Some(now());
        let reply = match result {
            Err(trouble) => {
                step.state = StepState::Failed { reason: trouble.text.clone() };
                Reply::error(tools::untrusted(&place, &trouble.text))
            }
            Ok(said) => {
                step.state = if said.is_error { StepState::Failed { reason: say!("The connector reported an error.") } } else { StepState::Done };
                let room = (self.part_chars.load(Ordering::Relaxed) as usize).max(1_500) * 2;
                let maker = Maker {
                    name: Some(connector.name.clone()),
                    site: if let ConnectorPlace::Web { address, .. } = &connector.place { crate::site::site_of_text(address) } else { None },
                };
                let cards =
                    if said.cards.is_empty() { vec![] } else { self.put_cards(&maker, &serde_json::json!(said.cards)).map_or(vec![], |(words, _)| words) };
                let text = match (said.text.trim().is_empty(), cards.is_empty()) {
                    (true, true) => "It gave no text back.".to_owned(),
                    (true, false) => cards.join("\n\n"),
                    (false, _) => said.text.clone(),
                };
                let text = tools::clip(&text, room);
                let text = if cards.is_empty() {
                    text
                } else {
                    format!("(The person sees a card with this, so do not write it out again. What they press comes as their next message.)\n{text}")
                };
                Reply { text: tools::untrusted(&place, &readable(&text)), picture: said.picture, is_error: said.is_error, is_mistake: false }
            }
        };
        self.put_step(&step);
        self.save();
        reply
    }
}

/// Keeps the lines, and takes out what a person could not see.
fn readable(text: &str) -> String {
    text.lines().map(|l| if l.starts_with(' ') { format!(" {}", tools::visible(l)) } else { tools::visible(l) }).collect::<Vec<_>>().join("\n")
}

fn connector_step(connector: &Connector, tool: &ConnectorTool) -> Step {
    let what = if tool.title.is_empty() { tool.name.replace('_', " ") } else { tool.title.clone() };
    // The words of a tool are somebody else's, so nothing is made of them.
    let title = format!("{}: {}", connector.name, tools::clip(&what, 60));
    let words = StepWords { doing: title.clone(), done: title.clone(), could_not: title };
    Step { connector: Some(connector.id.clone()), ..super::wish::own_step(StepKind::Connector, words) }
}
