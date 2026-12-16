CREATE TABLE IF NOT EXISTS assistant_profiles(id TEXT PRIMARY KEY, data TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS navigation(id TEXT PRIMARY KEY, label TEXT, position INTEGER);
-- Name of the main row and pictures of every row. Other names stay in navigation and spaces.
CREATE TABLE IF NOT EXISTS channel_looks(id TEXT PRIMARY KEY, title TEXT, icon TEXT, original TEXT);
CREATE TABLE IF NOT EXISTS rooms(id TEXT PRIMARY KEY, title TEXT, forum TEXT, tags TEXT, typingUntil INTEGER DEFAULT 0, activity INTEGER DEFAULT 0, version TEXT);
CREATE TABLE IF NOT EXISTS messages(seq INTEGER PRIMARY KEY, id TEXT UNIQUE, room TEXT, data TEXT);
CREATE INDEX IF NOT EXISTS room_page ON messages(room,seq);
CREATE TABLE IF NOT EXISTS attachments(id TEXT PRIMARY KEY, data TEXT);
CREATE TABLE IF NOT EXISTS deliveries(seq INTEGER PRIMARY KEY AUTOINCREMENT, audience TEXT, data TEXT);
CREATE INDEX IF NOT EXISTS recipient ON deliveries(audience,seq);
CREATE INDEX IF NOT EXISTS room_replies ON messages(room,seq) WHERE json_extract(data,'$.author')='engine';
CREATE TABLE IF NOT EXISTS owner_reads(room TEXT PRIMARY KEY, readSeq INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS progress(room TEXT PRIMARY KEY, delivery INTEGER, status TEXT);
CREATE TABLE IF NOT EXISTS replied(room TEXT PRIMARY KEY, throughSeq INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS spaces(
        id TEXT PRIMARY KEY, data TEXT NOT NULL, archived INTEGER NOT NULL DEFAULT 0,
        contentVersion INTEGER NOT NULL DEFAULT 0, due INTEGER, attempted INTEGER, failed INTEGER NOT NULL DEFAULT 0
      );
CREATE TABLE IF NOT EXISTS space_html(
        id TEXT NOT NULL, version INTEGER NOT NULL, source TEXT NOT NULL, created TEXT NOT NULL, PRIMARY KEY(id,version)
      );
CREATE TABLE IF NOT EXISTS post_details(id TEXT PRIMARY KEY, data TEXT NOT NULL,state TEXT NOT NULL DEFAULT '{}');
CREATE TABLE IF NOT EXISTS post_meta(id TEXT PRIMARY KEY, meta TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS events (id INTEGER PRIMARY KEY AUTOINCREMENT, at TEXT NOT NULL, type TEXT NOT NULL, subject TEXT NOT NULL, data TEXT NOT NULL);
-- One sealed handle per phone for the push relay. A dead one is kept so the app learns to replace it.
CREATE TABLE IF NOT EXISTS push_handles(
  device TEXT PRIMARY KEY, handle TEXT NOT NULL, dead INTEGER NOT NULL DEFAULT 0,
  problem TEXT, quietProblem TEXT, at TEXT, node TEXT
);
-- The phone (Tailscale node) of each app that an extension pushes to.
CREATE TABLE IF NOT EXISTS push_direct(device TEXT PRIMARY KEY, node TEXT NOT NULL);
-- What the hub last applied from the files of the working folder.
CREATE TABLE IF NOT EXISTS file_state(key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS file_posts(id TEXT PRIMARY KEY, forum TEXT NOT NULL, file TEXT NOT NULL, hash TEXT NOT NULL, removed INTEGER NOT NULL DEFAULT 0);
-- Rooms whose file is gone. Their messages are kept.
CREATE TABLE IF NOT EXISTS hidden_rooms(id TEXT PRIMARY KEY);
CREATE TABLE IF NOT EXISTS snapshot (key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS character_rigs(
  assistant TEXT NOT NULL, slot TEXT NOT NULL, id TEXT UNIQUE NOT NULL,
  riv BLOB NOT NULL, portrait BLOB NOT NULL, PRIMARY KEY(assistant,slot)
);
