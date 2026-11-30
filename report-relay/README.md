# Problem-report relay

When a starter fails and the person answers yes to "Send a problem report?", the report goes
straight to this repo's issues, with no GitHub account needed on their side. Filing an issue needs
a token. A token inside the PassPad download could be pulled out by anyone, so a tiny Cloudflare
Worker (free) holds it and files the issue.

Until this is set up, the starters fall back to opening a pre-filled issue page (that needs a
GitHub account). No new release is needed to switch it on: the starters read the relay address
from `report-relay.txt` in the repo each time.

## Set it up (about 5 minutes)

1. **Token:** GitHub → Settings → Developer settings → Fine-grained tokens → Generate.
   Repository access: only `ianmadez/passpad`. Permissions: **Issues: Read and write**. Nothing
   else.
2. **Deploy** (needs a free Cloudflare account):

   ```sh
   cd report-relay
   npx wrangler login
   npx wrangler secret put GITHUB_TOKEN   # paste the token
   npx wrangler deploy                    # prints https://passpad-report-relay.<you>.workers.dev
   ```

3. **Switch it on:** put that URL, alone on one line, in `report-relay.txt` at the repo root, then
   commit and push it to `main`.
4. **Check:** `curl -X POST <url> -H "content-type: application/json" -d '{"title":"[starter] relay test","body":"test","source":"starter"}'`
   should answer with an issue URL. Close that issue.

## What it accepts

JSON `{ title, body, source, version }`, at most 24 KB. It caps the title and body, makes
`@mentions` inert, and labels issues `bug` + `auto-report`. It allows 5 reports per IP per hour.
The starters already remove passwords, login URLs, and the Windows user and PC names before
sending.

To switch it off, empty `report-relay.txt` or delete the token.
