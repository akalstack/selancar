# Security

Nua is a young beta. Fixes come with the newest version only, and older ones get none. Nua looks for a new one by itself, unless you turned that off. For banking and work accounts, a browser with more people behind it is the safer choice for now.

## Report a vulnerability

Please do it in private: **[Report a vulnerability](https://github.com/akalstack/nua/security/advisories/new)** on GitHub. If that does not work, open an issue that asks for a private contact, without any details of the problem.

Tell us the version (**Nua > About Nua**) or the commit, your version of macOS, the steps, and what somebody could do with it. Leave out passwords and private data.

## What belongs where

- **AI that does something without asking, or reads what it should not,** is a security problem here. So is a page that gets AI to do it. [What is known so far](docs/ai-core.md#known-limits)
- **Chromium:** a problem in its own code belongs to [Chromium](https://www.chromium.org/Home/chromium-security/reporting-security-bugs/), and one in our patches in `chromium/` belongs here
- **WebKit:** a problem in it belongs to [Apple](https://support.apple.com/en-us/102549)

If you are not sure, report it here.
