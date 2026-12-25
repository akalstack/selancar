# Stage 4AJ: one Gallery, inside Settings
Written on 2026-12-25. Not built or tested yet: that happens once for all open parts together.

## What changed
The Gallery is a page of Settings. Every way leads there, and a tab kept from before opens it too. Its list on the left is gone: **Discover**, **Added**, the search, a menu of kinds and the cards stand on the page. The search of Settings finds apps, skills and themes as well.

What was called a connector is called an **app** everywhere. In code and files the old word stays, so nothing that was saved has to be moved.

- **The button says what happens.** **Connect** is only there when the service lets Selancar in without anybody registering it first. For the others the button is **Open**: it opens the website, and AI works with the page the person is signed in to. The page of the app says why, with the address where the service says it.
- **A sign-in that was refused or closed leaves nothing behind.** The app is taken away again and the reason stands on the page. Closing the tab of the sign-in ends the waiting.
- **Whose account it is** is shown when the service names it in its answer. It is cut and cleaned like every other text from outside.
- **Request an App** opens a prepared page of the public repository. Selancar sends nothing by itself.

Not built: a list on **Discover** cannot be hidden.

## What each service allows
Read on 2026-12-25 in the documentation of each service. Nobody registered anywhere, signed in or accepted terms.

| Service | Rule | Where it says so | In the list |
| --- | --- | --- | --- |
| Amplitude | Works with any MCP client | [Other clients](https://amplitude.com/docs/amplitude-ai/amplitude-mcp/other-clients) | Connect |
| Granola | A client registers by itself | [MCP](https://docs.granola.ai/help-center/sharing/integrations/mcp) | Connect |
| Miro | The same. 100 calls a day in the free plan, and an administrator turns it on in Enterprise | [Questions](https://developers.miro.com/docs/miro-mcp-server-frequently-asked-questions) | Connect |
| ClickUp | Custom clients may connect | [MCP server](https://developer.clickup.com/docs/connect-an-ai-assistant-to-clickups-mcp-server) | Connect |
| GitLab | A client registers by itself, at most ten times an hour from one address | [MCP server](https://docs.gitlab.com/user/model_context_protocol/mcp_server/) | Connect |
| monday.com | A client registers by itself, and an administrator of the account approves it | `gallery/connectors.json` | Connect |
| Ashby | An administrator turns it on. Beta | `gallery/connectors.json` | Connect |
| Trello, Notion, Linear, Todoist, Sentry, Stripe, Atlassian | A client registers by itself | `gallery/connectors.json` | Connect |
| Asana | Registered by hand, with a secret | [MCP server](https://developers.asana.com/docs/integrating-with-asanas-mcp-server) | Open |
| HubSpot, Canva | Registered by hand, with a secret | `gallery/connectors.json` | Open |
| Zoom, Google | Registered by hand and reviewed | `gallery/connectors.json` | Open |
| Slack | Only apps of its marketplace, or a company's own | `gallery/connectors.json` | Open |
| Dropbox, Figma | Only clients they chose | `gallery/connectors.json` | Open |
| Salesforce, Outlook, Teams, SharePoint | An administrator of each company sets it up, and it is billed by use | `gallery/connectors.json` | Open |
| Loom | Only as a part of Atlassian | `gallery/connectors.json` | Open |
| LinkedIn | No server was found | `gallery/connectors.json` | Open |

**A secret is the main obstacle.** Asana, HubSpot, Canva and the web sign-in of GitHub want one that belongs to the app. Everybody can read a secret out of a Mac app, so it would need a small service of ours in between. That is a decision of the owner.

## Not tried
No real service was asked. The made-up one in `Tools/demo/connector.py` stands for all of them.
