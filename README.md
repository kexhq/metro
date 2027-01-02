<p align="center">
<img src="src/metro/wordmark.svg" height="111" alt="Metro">
</p>

[![CI](https://github.com/kexhq/metro/actions/workflows/ci.yml/badge.svg)](https://github.com/kexhq/metro/actions/workflows/ci.yml)

A Rails- and Phoenix-like web framework for [Kex](https://github.com/kexhq/kex).
Pages are rendered on the server and kept live over a WebSocket; forms are
checked by declared validations; sign-in rests on hashed passwords and
server-side sessions.

Metro was extracted from a working application and holds what that
application needed and nothing speculative. It routes requests itself, on
Kex's `Net.HTTP`; the database is [Harmat](https://github.com/kexhq/harmat)'s.

| | |
| --- | --- |
| `Metro.Router`, `Metro.Path` | routes, pipelines and scopes; addresses said once |
| `Metro.WebRequest`, `Metro.Plugs` | what a plug and an action are handed, and the plugs every application wants |
| `Metro.Live.Socket`, `Hub`, `Presence`, `Client` | live pages: one tab's WebSocket, telling the other tabs, "is typing", and the browser script |
| `Metro.Validation` | `validates(…)` rules, checked into a changeset |
| `Metro.Auth.Password`, `Metro.Auth.Token`, `Metro.Cookies` | password hashes, session tokens, cookies |
| `Metro.Auth.Attempts`, `Metro.Auth.Browser` | making somebody who guesses passwords wait, and not the owner on their own browser |
| `Metro.Environment` | `METRO_ENV`, `PORT` and `HOST` |
| `Metro.Clock`, `Metro.Id` | the time as a number; ids for rows |
| `Metro.TimeZones` | the names of the world's time zones |
| `Metro.Storage` | files people upload, kept in a folder or elsewhere |
| `Metro.Assets`, `Metro.Static` | stylesheets addressed by their contents; files of `public/` |
| `Metro.Decimal` | decimals as scaled integers |
| `Metro.Welcome` | the first page of a new application, with the versions it runs on |

It needs Kex 0.4.1 or newer.

## Routing

```ruby
let routes = Metro.Router.define do
  pipeline(:application, [providing(:hub, hub)])
  pipeline(:browser, [Metro.Plugs.sameOrigin, Metro.Plugs.unstored])
  pipeline(:members, [App.Controllers.Application.signedIn])

  scope "/", via: [:application, :browser, :members] do
    get("/", ~show)
    get(App.Paths.channelPath.template, ~show)
    post("/signout", ~signOut)
    live("/live") { |request, socket| App.Controllers.Chat.joined(request, socket) }
    resources("/channels", App.Controllers.Channels.resource)
  end

  static("public")
end

routes.start("127.0.0.1", 4000)
```

- A **pipeline** is a named list of plugs; a **scope** puts a path in front of
  its routes and runs them through pipelines, after those of the scope around
  it.
- A plug and an action are the same thing, `WebRequest -> WebRequest`. A plug
  notes something for the action (`request.assign(:user, user)`) or responds
  (`request.redirect("/signin")`), and a request that has a response goes
  no further. An action reads (`request.param("name")`, `request.cookie(…)`,
  `request.assigned(:user)`) and responds (`request.html(…)`,
  `request.json(…)`, `request.redirect(…)`).
- A **live** route is a WebSocket behind the same plugs as a page.
- `resources` declares the usual seven routes for the actions a `Resource`
  record has.
- `Metro.Path.define("/:organization/channels/:name")` is an address said
  once: `.template` for the route, `.filled({…})` for a link,
  `.captured(address)` to read one back.
- `routes.call(Metro.WebRequest.build("GET", "/"))` handles a request without
  a server, for specs; `routes.listing` is every route, in order.
- `Metro.Plugs.providing(:hub, hub)` notes something on every request, which
  an action reads back with `request.assigned(:hub)`; `sameOrigin` refuses a
  form or a socket from another site, and `unstored` tells the browser not
  to keep a page that is one person's.
- `get("/", Metro.Welcome.show("Chat Room", [("Sign in", "/signin")]))` is the page
  a new application starts with. It shows the versions of Metro, Harmat, Kex and
  Erlang in development, and nowhere else.
- `static("public")` serves the files of a directory, with what a browser
  needs to keep them; `Metro.Assets.marked(markup, "public", ["/app.css"])`
  puts a mark of a file's contents on its address, so that the address
  changes exactly when the file does.
- An action that raises, or sends nothing, is a 500, and is logged with the
  route it was.

Import an action by name and refer to it bare (`~show`). A reference that
spells out the module (`~App.Controllers.Home.show`) passes the checker but
fails when the program is built or run.

### The database is not passed along

Harmat's queries reach the database through a capability,
`Harmat.Connection`, and not through something on the request. An
application installs its database around *building* its routes as well as
serving them:

```ruby
with Harmat.Connection = store do
  Metro.Application.run("Chat", args, store) { Config.Routes.routes }
end
```

An action reaches the connection that was in force when its route was
written, not the one in force when a request arrives — so routes built
outside the `with` fail with "no database connected".

## Where the application is running

```ruby
match Metro.Environment.current do
  Ok(Production) => …
  Ok(environment) => IO.printLine("running in ${environment.label}")
  Error(reason) => …      # METRO_ENV names none of the three
end

Metro.Environment.port   # PORT, or 4000
Metro.Environment.host   # HOST, or 127.0.0.1
```

| Variable | |
| --- | --- |
| `METRO_ENV` | `development` (the default), `test` or `production`; anything else is an error, not a guess |
| `PORT` | the port to listen on; 4000 unless set |
| `HOST` | the address to bind; 127.0.0.1 unless set |

An application does not name an environment variable of its own for this:
what differs between environments — which database, say — it decides from
`Metro.Environment.current`, in its `config/`.

## Starting an application

Metro ships a generator for the skeleton every application shares: the
Rails-style layout (`app/`, `config/`, `db/`), a database store with users
and sessions migrations, registration and sign-in behind plugs, one live page
to start from, specs, one of them in a browser, and a `Dockerfile` and
`docker-compose.yml` that run the application beside PostgreSQL.

```sh
tey new chat --app && cd chat
tey add metro --git https://github.com/kexhq/metro   # asks to approve its plugin
tey generate metro:app --force                       # replaces what `tey new` wrote
tey install                                          # asks to approve Harmat's
tey server                                           # http://localhost:4000
```

On Linux add `--unconfined` to `tey generate`: Tey runs plugins in a sandbox, and
has one only on macOS.

Metro is the only one to name. The generator writes the others into
`package.kex`, at the releases this Metro was made with: Harmat for the
database, and Shakespeare for the browser specs (`tey test:browser`).

The database is reached through ODBC, which each machine needs once: `brew
install unixodbc sqliteodbc`, or on Debian `apt install unixodbc-dev
libsqliteodbc gcc curl`. Homebrew's Erlang comes without its own part of ODBC;
`tey server` builds it into `db/odbc` the first time.

`--name chat_room` names the app differently from its directory; `--metro`
and `--harmat` take those two from another git address, at its main branch.

Once the app exists, Harmat's plugin adds migrations to it:

```sh
tey generate harmat:migration --name add_channels --force
tey db:migrate
tey db:rollback      # undoes the newest; `tey db:rollback 3` undoes three
```

The first writes `db/migrate/N0003_add_channels.kex` and adds it to the list in
`db/migrations.kex`; `--force` lets it change that list. Say in the new file what
the migration does, and declare the same in `db/schema/`: the server refuses to
start while the two disagree.

From a Metro checkout the same generator runs in one step:

```sh
tey new-app ../chat
```

## The console

`tey console` opens the application in Kex's REPL, as `bin/rails console`
does: its modules and its dependencies' are in reach, and a query reaches
the database this environment uses.

```
$ tey console
kex(beam)> DB.Repositories.Users.count
=> Ok(0) : Result<Integer, String>
```

`tey console` is Tey's own command. It builds the application, then enters the
lines of `config/console.init` as if typed before the first prompt; `package.kex`
names that file. `/with` keeps a capability installed for the whole session:

```
/with Harmat.Connection = Config.Database.open.try
```

An application that logs its queries adds its logger the same way, before the
connection: `/with Harmat.Logger = Config.Logging.queries`.

The file's last line loads the modules in `app/models`. Kex 0.4.1 and older do
not know a record until its module is loaded, and a query for one failed with `not a
record type` (kexhq/kex#1696). Without it, the generated `spec/console.spec.kex`
fails on those versions.

## Live pages

A live page is three things you supply — a starting state, a function from
(state, event) to the next state, and a function from state to markup — run
against a WebSocket:

```ruby
live "/live" do |request, socket|
  Metro.Live.Socket.attached(
    socket, hub, user.id, Tab {},
    { |tab, event| handled(tab, event) },  # -> (Tab, Bool): next state, did shared data change?
    { |tab| markup(tab) }                  # -> String: the live region
  )
end
```

`live` is a route like any other: the request has been through the scope's
plugs before the socket is opened, so who is asking is already known.

The browser half is one script, served by `Metro.Live.Client.route`:

```html
<main id="app">…the live region, rendered on the server…</main>
<span id="status" data-state="connecting"></span>
<script src="/metro/live.js"></script>
```

- A click on any element with `data-event="name"` sends that event with the
  element's other `data-*` attributes as fields.
- A `<form data-live="save">` sends its fields as `save` on submit, and as
  `change` while it is being typed into — once the typing pauses, and at once
  when the field is left. `data-live-change="draft"` names that event
  instead, and `data-live-pause="1000"` makes the pause that many
  milliseconds: a message box that keeps a draft.
- An element with class `backdrop` is a modal: Escape or a click on the
  backdrop sends `cancel`, and Tab stays inside it.
- `data-live-reset` on a form empties it once it is sent (a message box);
  `data-live-quiet` keeps it from reporting each keystroke.
- `data-stick="bottom"` on an element with an id keeps a growing list scrolled
  to its newest end, unless the reader has scrolled up.
- `data-insert="😄" data-target="#box"` on a button types into a field without
  a round trip.
- Every reply is the live region rendered again; the script patches the page,
  keeping what is being typed.
- `data-live-path="/channels/general"` on an element of the live region puts
  that address in the address bar after a render; back and forward send a
  `visit` event with a `path` field, and the socket is opened with
  `/live?at=<the page's address>`. `data-live-title` sets the document title.
- A field with `autofocus` and an id takes the focus when a patch brings it in.
- `data-wrap="*" data-target="#box"` on a button puts the mark either side of
  the selection in a field.
- `data-live-enter` on a textarea of a live form makes Enter send the form and
  Shift+Enter start a new line.
- `data-live-keep` on an element keeps a patch from writing over it: the
  `#status` request indicator, when it is inside the live region, or a form
  whose fields should keep what is typed in them while the page changes
  around it.
- `<details data-menu>` is a menu: it stays open across patches, and closes
  when something in it is chosen, on a click elsewhere, or on Escape.
- `data-live-hook="Name"` gives an element the application's own script:
  `window.Metro.hooks.Name`, an object with `mounted()`, `updated()` and
  `destroyed()`, called with `this.el` the element and `this.send(fields)`
  to send an event. Register hooks in a script of your own
  (`(window.Metro = window.Metro || {}).hooks = { … }`), before or after
  Metro's. What a hook adds inside the live region is patched away: put it
  on `document.body`, or under `data-live-keep`.
- The server is told whether the page is in front of the person — shown,
  and its window focused — as an `attention` event with `on` "true" or
  "false", when the socket opens and whenever that changes: what arrives
  while nobody looks has not been seen.
- `data-live-typing` on a live form sends a `typing` event, at most every few
  seconds, while somebody types in it; `data-live-until="<ms since 1970>"`
  takes an element off the page when its time is up. `Metro.Live.Presence`
  is the process that remembers such notes ("is typing", "Deploying") until
  they lapse.

`Metro.Live.Hub` groups connections — by user, by channel, by whatever shares
data. When a step reports that shared data changed, the rest of the group is
told its page is stale and asks for a fresh render.

## Validation

```ruby
let registration = rules do
  validates("email", "Email", [present, emailAddress])
  validates("password", "Password", [present, sized(10, 200)])
  inOrder("startDate", "endDate", "The end date is before the start date.")
end

let changeset = Metro.Validation.checked(registration, values)
changeset.valid?          # false
changeset.errors          # [("email", "Email is required."), …]
changeset.on("email")     # ["Email is required."]
```

Checks: `present`, `sized`, `decimal`, `moreThanZero`, `atMost`,
`calendarDate`, `emailAddress`, `timeZone`, and `passing` for one of your
own. Besides `validates`, a rule list takes `inOrder(earlier, later,
message)` for two dates, and `confirmed(field, again, message)` for a
password typed twice: compared exactly, and only when the second is given.
`Metro.Validation.permitted(entries, names)` keeps only the fields a form may
set.

## Authentication pieces

```ruby
let stored = Metro.Auth.Password.hashed(password)     # pbkdf2-sha256$600000$salt$key
Metro.Auth.Password.matches?(password, stored)        # constant-time

let token = Metro.Auth.Token.fresh                  # give this to the browser
Metro.Auth.Token.digest(token)                        # store this

request.withCookie(Metro.Cookies.issued("session", token, 2592000, secure?))   # HttpOnly; SameSite=Lax
request.cookie("session")
request.withCookie(Metro.Cookies.cleared("session"))

pipeline(:browser, [Metro.Plugs.sameOrigin])          # no POST from another site
```

Guessing is slowed down by `Metro.Auth.Attempts`: five wrong passwords cost
nothing, and after them each further attempt waits, from two seconds up to a
minute. Nothing is locked.

```ruby
let attempts = Process.spawn(Metro.Auth.Attempts.Attempts {})   # one for the application

let key = Metro.Auth.Attempts.key(email, stored, request.cookie("app_browser"))
match Metro.Auth.Attempts.limited(attempts, key) { signIn(email, password) } do
  Ok(outcome) => …                                        # what signIn answered
  Error(wait) => Metro.Auth.Attempts.refusal(wait)        # "Too many attempts. Try again in 4 seconds."
end

Metro.Auth.Browser.recognition(stored)                    # the app_browser cookie, once signed in
```

A browser its owner has signed in on is counted apart, so somebody guessing
elsewhere does not make them wait. The count is for each account, in memory:
one password tried on many accounts is not slowed down, and a restart starts
it over.

Metro supplies the pieces; where users and sessions are stored is the
application's.

## Time and ids

```ruby
Metro.Clock.seconds             # since 1970: when a session expires
Metro.Clock.milliseconds        # when a message was sent, when a note lapses
Metro.Clock.microseconds

Metro.Id.generate(prefix: "u")    # "u1791741238785550-6": a new row's id
Metro.Id.serial                   # 6: a tab, a seat — unique while this node runs
```

The clock is the standard library's (`Time.Clock`), so a spec that replaces
it moves these too. A generated id is its kind's prefix, the microsecond it
was made in and a serial number: the prefix says what it is an id of
wherever it turns up, and the time keeps ids of one kind in the order they
were made.

`Metro.TimeZones.NAMES` lists the IANA time zone names — one for each
place in tzdata's zone.tab, and UTC — for a person to pick theirs from;
`known?(name)` says whether a name is one, and the `timeZone` check asks it
of a form's field. They are names only, until Kex's clock knows named zones.

## Files people upload

`Metro.Storage` keeps uploaded files, as Active Storage does: in a folder
unless the application installs something else. A service is a capability,
so swapping the folder for another provider is one `with` where the
application starts:

```ruby
# The default: ./storage, or METRO_STORAGE_ROOT.
with Metro.Storage = Metro.Storage.Disk { root: "/var/lib/app/files" } do
  site.start(host, port)
end
```

Another provider is a record that implements `put`, `get` and `delete`
by key: `make S3, implement: Metro.Storage do … end`. Metro has only the
folder for now: S3 needs HMAC-SHA256 in Kex (kexhq/kex#459).

A page marks where files may be dropped. Dropped, pasted or chosen files
are POSTed one by one, each as a request's whole body; the event is then
sent with whatever the upload route sent back:

```html
<section data-live-drop="share">
  … <input type="file" multiple>
</section>
```

```ruby
post("/uploads", ~uploaded)   # behind the plugs that say who may upload

foul uploaded(request: WebRequest) -> WebRequest do
  match Metro.Storage.received(request) do
    Ok(blob) => request.json(200, {"file": blob.key, "name": blob.filename})   # → a `share` event with these fields
    Error(reason) => request.json(422, {"error": reason})                      # → `share-failed`
  end
end

Metro.Storage.served(request, blob)   # the file, to someone allowed to see it
```

`received` takes the name from `X-Filename` and the type from
`Content-Type`, stores the bytes under a new key and returns a `Blob`:
key, file name, type, size and SHA-256. What a file belongs to and who may
read it is the application's to keep. `served` shows only pictures, plain
text and PDF in the page, never sniffs, and sandboxes what it sends;
anything else is a download. A file can be up to 10 MiB: that is the largest
body `Net.HTTP` takes unless told otherwise, and Metro does not change it.

## Also

`Metro.Decimal` — decimals as scaled integers (`scaled("1 250,5", 2)` is
`Just(125050)`), until Kex has a `Decimal`.

## Not here yet

Localization: every message Metro produces (validation errors, the
same-origin refusal) and every generated page is English text in the code.
Components and a view tree, diffing on the server, row-level sync, sessions
and CSRF as one construct, generators beyond `app`. See the plan in Kex's
`docs/web-stack-plan.md`.

## Develop

```sh
tey install
tey test
```

## License

Metro is licensed under the GNU Lesser General Public License, version 3
or (at your option) any later version (`LGPL-3.0-or-later`).
See [COPYING.LESSER](COPYING.LESSER) and [COPYING](COPYING) for the license terms.
