# The Gallery

Everything the Gallery shows lies in this folder, as plain files. `scripts/gallery.py` checks each entry and puts all of them into one list, `gallery.json`, which comes with the app. There is no server behind it.

## A skill

A folder in `skills/` with a `SKILL.md`, in the open [Agent Skills](https://agentskills.io/specification.md) format. Copy one that is there. Beside `name`, `description` and `license` it has in `metadata`:

| Name | What |
| --- | --- |
| `author` | Who made it, as people read it |
| `selancar-title` | Its name in the app |
| `selancar-category` | Reading, Writing, Shopping, Daily life, Learning, Work or Mail |
| `selancar-version` | A number that goes up with every change |
| `selancar-sites` | Only when it is for certain sites, with commas |
| `selancar-connectors` | Connectors it can use instead of a page, by their ids, with commas. With a site of the same service it uses the connector when the person is signed in, and the page when not |
| `selancar-roles` | Tools by what they are for, such as `"tickets, code"`. The person says once which service that is |
| `selancar-needs` | Those of its connectors, roles and sites it cannot do without |
| `selancar-start` | Where it begins, when that is not the front page: https addresses on its sites, with commas |
| `selancar-open` | `"all"` when it needs all of its services. Otherwise it works with one of them |
| `selancar-words` | `"none"` when it starts without a further word, as soon as somebody chooses it |
| `selancar-example` | What a person could write to try it, with at most 60 characters |
| `selancar-starter` | `"yes"` when it comes with Selancar |

Further texts may lie beside it. Scripts may not.

## A connector

An entry in `connectors.json` with the public address from the maker's own documentation, which `about` links to. `sign_in` is `none`, `browser`, `app` (the person registers Selancar at the service first) or `key`.

A service that lets in no app like Selancar yet has `website`: then `address` is its website, the row says **Open**, and nothing is ever connected. **Read the service's own rules first**, link them in `about`, and never go by an address that answers: an open registration address does not say that we may come in. `sites` are its websites, `note` is one sentence a person should know before (at most 200 characters), and `beta` stays until somebody signed in for real and did one task with it.

## A macro

A file `macros/<id>.json`. The ready macros come with Selancar itself for now (`ReadyMacros.swift`), so there are none here yet. This is what an entry has, and `macro` is what **Save as a File** in Settings writes:

```json
{
  "version": 1,
  "title": "Accept the usual download",
  "description": "What it does, in one sentence.",
  "maker": "Selancar",
  "category": "Work",
  "sites": ["example.com"],
  "needs_ai": false,
  "macro": {"steps": []}
}
```

`needs_ai` says whether one of its steps asks an AI. With AI off, the Gallery shows only macros without such a step. What is inside `macro` belongs to the part of Selancar that runs macros, and the Gallery hands it over as it is.

## The first page

`discover.json` has what Discover shows, chosen by hand and the same for everybody: `start` with three skills, `services` with their sites and connector, `roles` with the services that can fill them, `packages`, `lists`, and `themes`, the names of ready themes that come with Selancar. The icon of a service has its `id` as its name in `Resources/Services`. A package is only a list of skills, services and roles that are set up in one go, for one app or, with `is_work`, for a kind of work. It holds nothing that its parts do not have.

A skill that uses services says what to find out and not where to click, because it has to work with the connector and on the website. It reads first, and changes something only as a draft or after a yes.

There are no numbers of downloads and no ratings, because Selancar does not count its users.

## What is looked at

The script refuses characters that nobody can see, names that look like another one, scripts, unknown sites, words that ask to hide something from the person, and a change without a new version. A person reads every entry before it gets in: is it useful to anybody, is it honest, and does it do no more than it says?
