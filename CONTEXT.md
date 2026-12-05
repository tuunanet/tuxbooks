# ExoShelf

ExoShelf is a local-first ebook library and reader for EPUB and PDF. This
context covers the vocabulary shared by the library, the readers, and the
document workers.

## Books and library

**Book**:
The durable unit a reader thinks of as one title. It owns reading progress,
annotations, collection membership, metadata overrides, last-opened, and
provider links, and it can exist with no file in the library.
_Avoid_: title, volume (for the durable record)

**Book file**:
A copy of a book at an absolute path. A book can have more than one file; a
file belongs to exactly one watched folder or single-file import.
_Avoid_: copy, edition (an edition is a different book identity)

**Catalog**:
The local index of book files and their source metadata. It is derived from
the watched folders and does not own user state.
_Avoid_: library (that term means current membership)

**Library membership**:
The state of a book having at least one file inside a watched folder. Import
creates it; Remove and Unwatch end it. It never owns reading progress or
annotations.
_Avoid_: loose book, library entry

**Unavailable book**:
A book whose file row still belongs to a watched folder but whose file is
missing. It stays in the library until the file returns or the user removes it.
_Avoid_: orphan, loose book

**Detached records**:
Books with no current library membership. Their durable state stays readable
and the History settings section (Settings → History) lets the user relink or
forget them. The tab is "Detached records"; forgotten books have their own tab.
_Avoid_: reading history (the old sidebar view name), archive, trash (the
30-day restore list is the trash)

**Last known path**:
The path of the book file a detached record last had, the copy the reader
opens. A hint for finding the file again; it is not part of the book's
identity and never syncs.
_Avoid_: old path, last location

**Library place**:
A destination in the sidebar: a smart section or a collection place. Selecting
a place replaces the current place; places do not stack. Detached records are
not a place; they live in Settings → History.
_Avoid_: view (when it means a place), filter

**Smart section**:
A built-in library place defined by a rule over current library membership: All
Books, Recently Added, Recently Read, In Progress, or Finished. It is not a
collection and cannot be pinned, renamed, or reordered. Detached records are
kept out of the sidebar because they are maintenance data, not a browsing
view.
_Avoid_: special collection, smart collection, system collection

**Collection**:
A user-managed named set of books. Membership is user state and travels through
sync. A collection is not a library place until it is selected.
_Avoid_: shelf, folder, tag, playlist, smart collection

**Collection membership**:
The relation between a book and a collection, carrying its own added date. It is
separate from library membership and survives the book leaving the library.
_Avoid_: collection entry, tag

**Collection place**:
A library place formed by one or more selected collections. Multiple selected
collections combine as a union. The place is named by one or two collection
names, or by a count for three or more.
_Avoid_: collection filter, collection scope

**Pinned collection**:
A collection the user keeps at the top of the sidebar. Pinning affects sidebar
placement only; it is per-device UI state, not shared collection state.
_Avoid_: favorite (unless it means pinned), starred

**Added to collection**:
The date a book joined a collection, stored on the membership and used to order
a collection place. Distinct from Date added.
_Avoid_: date added (when the collection membership date is meant)

**Date added**:
The date a book entered the library. It orders All Books and is distinct from
Added to collection.
_Avoid_: recently added (that is the smart section)

**Reset reading data**:
Clearing a book's user state while keeping its identity and current file.
_Avoid_: delete book, clear library

**Forget book**:
Erasing a book's identity and user state. The current file, if any, is rebound
to a fresh identity; the old record stays restorable in the trash for 30 days.
_Avoid_: remove from library (that keeps the reading state)

**Relink**:
Attaching a file to an existing book. Reconnecting an unavailable file and
confirming a different edition as the same work are both relinks; only the
first keeps the same book identity automatically.
_Avoid_: reconnect (for a different edition)

**Edition link**:
A user-confirmed relation between two durable books that are different
editions of one work. The books stay separate identities: reading progress
copies as a percentage, the provider link and status move to the current
edition, and annotations stay with the original.
_Avoid_: merge, duplicate (an edition link is neither)

## Documents and engines

**Papers**:
GNOME's document viewer, formerly Evince. The reference point for ExoShelf' PDF
view behaviour.
_Avoid_: Evince (the earlier name)

**Engine**:
The component that turns document bytes into page rasters, page sizes, text
geometry, outline, and search results. EPUB-family formats share one and PDF has
its own; the format registry decides which one a book uses. The type is
`RenderEngine` in `frontend/src/lib/formats.ts`.
_Avoid_: backend, viewer, renderer

**Book format**:
What a book file is, decided from its extension at import: EPUB or PDF today.
Distinct from the engine that draws it (ADR 0012).
_Avoid_: file type, extension

**Format registry**:
The frontend table mapping each supported book format to its engine and display
label (`frontend/src/lib/formats.ts`). The library's format filter and the
reader's engine choice both read from it.
_Avoid_: format list, MIME table

**Format filter**:
The library header's multi-select filter over book formats. An empty selection
means every format, not no books.
_Avoid_: format tabs, file-type filter

**Engine seam**:
The boundary between the reader and its document engine. Reader code must not
depend on which engine is installed. Only the engine adapter crosses the seam.
_Avoid_: wrapper, abstraction layer

**Renderer**:
The Electron renderer process, where the reader UI runs. Not the document
engine.
_Avoid_: renderer (for the engine)

## PDF view

**View geometry**:
The layout and zoom mathematics that turn a document's page sizes and a zoom
state into page rectangles and scroll offsets. It is independent of the engine
and the UI framework.
_Avoid_: layout, zoom logic

**Reading anchor**:
The document point the reader holds across a position change: the viewport top
plus a quarter of the viewport height.
_Avoid_: scroll anchor

**Focal anchor**:
The document point under the pointer that a wheel or pinch zoom holds fixed. It
is held only on an axis that can scroll; an axis whose content fits the viewport
has no scroll range, so the page stays where the layout puts it.
_Avoid_: zoom center

**Keep-position**:
The scroll policy that preserves the reader's relative position through a
re-layout, as opposed to centering.
_Avoid_: preserve scroll

**Center on zoom**:
The scroll policy that holds a point fixed through an explicit zoom: the focal
anchor for a pointer zoom, the viewport center for a keyboard or toolbar step.

**Scale-and-swap**:
Holding a page's previous bitmap on screen, scaled to the new page box, while
its new-scale raster runs, then replacing it in one atomic blit. The visible
surface never blanks through a zoom commit.
_Avoid_: placeholder, stale raster

## PDF colour

**Color mode**:
The stored reader setting that decides how PDF pages are painted: default,
paper, dark, or invert.
_Avoid_: theme, dark mode

**Smart dark**:
The PDF reader's dark color mode, labeled "Smart dark" in the appearance menu. It
rasterizes each page through PDFium's category colour scheme, so path and text
colours are remapped while photographs keep their pixels.
_Avoid_: dark mode

**Color scheme**:
PDFium's category-level recoloring: path fill and stroke, text fill and stroke.
The mechanism behind the Smart dark mode, coarser than object-level recoloring.

## Data and storage

**App data**:
Everything ExoShelf stores to run: the catalog database, the cover cache, the
GPU fallback marker, and the browser caches and settings in the Electron config
directory. It never includes the user's book files.
_Avoid_: the library (that term means the books currently in the watch list)

**Cache**:
The subset of app data the app regenerates by itself: the Chromium browser caches
and the GPU fallback marker. The catalog, the cover cache, and the settings sit
outside it.
_Avoid_: app data, temporary files

**Watched folder**:
A directory the user added for ExoShelf to watch — by importing the folder
itself or any single file inside it. ExoShelf imports the books inside it
and keeps them in sync as files change.
_Avoid_: library location, book folder

**Unwatch**:
Removing a watched folder from the watch list. Its files stay on disk and its
books leave the library; their reading history is kept and reappears if the
files return. Only folders that are not inside another watched folder are ever
listed, so every one of them can be unwatched on its own.
_Avoid_: remove folder, stop tracking, delete books

**Sync folder**:
The user-chosen folder a cloud client already mirrors. ExoShelf writes only
inside its `ExoShelf` child and never calls the provider's API. See
[SYNC.md](docs/SYNC.md).
_Avoid_: cloud drive, remote, backup folder

**User state**:
The durable state a book owns: reading progress, annotations, metadata
overrides, collections and membership, last-opened, and provider links. Local
disappearance never deletes it.
_Avoid_: catalog data, file metadata

**Shared state**:
The subset of user state that travels between machines through a sync folder:
reading progress, annotations, metadata overrides, collections and membership,
last-opened, and cover-override blobs. The catalog, paths, and watched
locations are not shared.
_Avoid_: synced database, cloud library

**Device**:
One ExoShelf installation with a random id and a human name. Device streams are
kept apart in the sync folder; the name is display only.
_Avoid_: machine, client

**Book identity**:
The stable uuid for a book, assigned locally at import and linked to SHA-256
content-hash aliases, so a rewritten file keeps its identity and two
independently imported copies converge.
_Avoid_: content hash (that is only the discovery key), ISBN key

**Provider link**:
The record that one durable book is also tracked on a third-party reading
service, keyed by book identity and holding the remote id and last known
provider status. It survives the book leaving the library; see
[PROVIDERS.md](docs/PROVIDERS.md).
_Avoid_: account link (a link belongs to a book), sync binding

**Tombstone**:
A shared delete marker for an annotation or collection. It wins over a
concurrent edit and stays restorable from the trash for 30 days.
_Avoid_: deleted row, hard delete

**Sync issue**:
A failure or condition the sync subsystem records with one primary action, such
as Retry, Open folder, or Copy details. It clears when the condition clears;
only an informational row can be dismissed. See
[ADR 0015](docs/adr/0015-sync-recovery.md).
_Avoid_: sync error, warning dialog

**Sync attention**:
The Settings entry dot and the transition toast that show sync needs review
outside Settings. They appear only while sync is on and a condition is open.
_Avoid_: sync badge, warning banner

## Search

**Command palette**:
The sidebar search surface that finds books and collections and jumps to them.
It is not a view filter.
_Avoid_: search box, global search (when the palette is meant)

**View filter**:
The library header search that narrows the current library place. It is not the
command palette.
_Avoid_: search (bare), global search (when the view filter is meant)

**In-book search**:
A query over the text of the open book, returning matches in document order
with a location and a surrounding excerpt.
_Avoid_: find, full-text search (that term belongs to the library catalog)

**Search overlay**:
The transient search surface over the reader: a query field and a result list
that jumps to the picked match. It is not a navigation drawer tab.
_Avoid_: Spotlight (the Apple feature it borrows its interaction from), search dialog

## Verification

**Fidelity oracle**:
A native GNOME Papers build used as the authority for what correct view geometry
is. Tests compare the reimplemented geometry against it.
_Avoid_: reference implementation

## Snap Store distribution

**Publish**:
Upload a revision of a snap to the Snap Store and release it on one chosen
channel in a single store action.
_Avoid_: upload (ambiguous about whether a channel was chosen), deploy

**Promote**:
Move an already-uploaded revision between channels store-side, without a new
upload. Promotion to `stable` is always deliberate.
_Avoid_: release (for a channel move), push

**Classic snap**:
The store entry named `exoshelf`. It runs the app against the host's
libraries with the host's authority, and its store release waits on the
manual classic-confinement review. It is the renderer-sandboxed entry.
_Avoid_: the snap (ambiguous now that two entries exist), edge snap

**Strict snap**:
The store entry named `exoshelf-strict`, shown in the store under the same
ExoShelf title. It runs the app inside the snap's own confined runtime
instead of against the host's libraries, and its renderer runs without
Chromium's sandbox (ADR 0022).
_Avoid_: strict variant, sandboxed snap
