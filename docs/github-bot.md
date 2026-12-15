# GitHub: `webwizards-claude` bot for agent pull requests

Agents (Claude Code and others) open pull requests and write PR and issue comments as the **`webwizards-claude`**
GitHub App, through [`scripts/gh-bot`](../scripts/gh-bot). The PR author is then `webwizards-claude[bot]`, not the
repo owner, so the owner can approve those PRs and satisfy a "1 approval" rule without bypassing it.

- Commits keep the developer's own git identity (`git config user.*`); only pushes, PR creation and comments go through the bot.
- The bot never approves or merges: `gh-bot` refuses `gh pr review --approve` and `gh pr merge`.
- It covers the repositories of the projects this repo deploys: `poke-db`, `wwsd-site`, `jacobpotter-portfolio` and
  `cluster-gitops`. Adding a repository only means adding it to the App's installation.

| | |
|---|---|
| App | `webwizards-claude`, private, no webhook |
| Permissions | Contents, Pull requests, Issues, Workflows: read and write; Actions, Checks, Commit statuses: read; Metadata: read (mandatory) |
| Credentials | 1Password item `webwizards-claude` in vault `cluster`: field `app-id`, attached file `pem` (the private key) |
| Tokens | one installation token per `gh-bot` call, scoped to that one repository, valid 1 hour, never printed or stored |

Workflows: write is needed to push branches that change `.github/workflows/`. The read permissions let `gh-bot gh`
show checks and runs (`gh pr checks`, `gh run watch`).

## Using it

From a clone of any covered repository (the repo comes from the `origin` remote; override with `GH_BOT_REPO=owner/name`):

```bash
gh-bot check                                   # the App, its permissions, and whether it's installed here
gh-bot git push -u origin HEAD                 # push the current branch as the bot
gh-bot gh pr create --base main --fill         # open a PR authored by webwizards-claude[bot]
gh-bot gh pr comment 123 --body "..."          # comment on a PR
gh-bot gh issue comment 45 --body "..."        # comment on an issue
```

Reading (`gh pr view`, `gh pr checks`, `gh run list`) works with either your own `gh` or `gh-bot gh`. 1Password must be
unlocked: `gh-bot` reads the key with `op read` and pipes it straight into `openssl`. If `op` fails, stop and unlock
it rather than falling back to your own `gh`, which would make you the PR author again.

`~/.local/bin/gh-bot` is a symlink to `scripts/gh-bot` in this clone, so it is on `PATH` in every project.

## Setting it up (once)

Each step is done by the owner in a browser or terminal; nothing here runs automatically.

1. **Register the App** with every setting pre-filled; review the form and click **Create GitHub App**:

   <https://github.com/settings/apps/new?name=webwizards-claude&description=Opens%20pull%20requests%20and%20comments%20for%20Claude%20Code%20and%20other%20agents%20on%20Web%20Wizards%20projects.&url=https://github.com/JacobPotter/cluster-gitops/blob/main/docs/github-bot.md&public=false&webhook_active=false&contents=write&pull_requests=write&issues=write&workflows=write&actions=read&checks=read&statuses=read>

2. On the App's page, note the **App ID**, then **Private keys → Generate a private key**. GitHub downloads a `.pem` file.

3. **Store both in 1Password** and delete the download (this reads the file without printing it):

   ```bash
   op item create --vault cluster --category "API Credential" --title webwizards-claude \
     'app-id[text]=<APP ID>' 'pem[file]=<path to the downloaded .pem>'
   rm <path to the downloaded .pem>
   ```

   Keep the field names free of dots: in `op`'s assignment syntax a `.` separates a section from a field, so
   `private-key.pem[file]=...` would store a file named `pem` in a section named `private-key`.

4. **Install the App**: its settings → **Install App** → `JacobPotter` → **Only select repositories** →
   `poke-db`, `wwsd-site`, `jacobpotter-portfolio`, `cluster-gitops`.

5. **Link the helper** and check it from each repository:

   ```bash
   ln -sf ~/GolandProjects/cluster-gitops/scripts/gh-bot ~/.local/bin/gh-bot
   cd ~/GolandProjects/poke-db && gh-bot check
   ```

Rotate the key from the App's **Private keys** section: generate a new one, replace the `pem` file in the 1Password
item, then delete the old key on GitHub.
