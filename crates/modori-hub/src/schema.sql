CREATE TABLE IF NOT EXISTS assistant_profiles(id TEXT PRIMARY KEY, data TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS navigation(id TEXT PRIMARY KEY, label TEXT, position INTEGER);
-- Name of the main row and pictures of every row. Other names stay in navigation and spaces.
CREATE TABLE IF NOT EXISTS channel_looks(id TEXT PRIMARY KEY, title TEXT, icon TEXT, original TEXT);
-- The owner's own icons by the SHA-256 of the file they came from. One without an id was deleted while an extension still names it.
CREATE TABLE IF NOT EXISTS icons(hash TEXT PRIMARY KEY, id TEXT UNIQUE, type TEXT NOT NULL);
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
-- What the assistant knows about the owner, see knowledge.rs. Changed facts are closed, not deleted.
CREATE TABLE IF NOT EXISTS memories(
  seq INTEGER PRIMARY KEY, id TEXT UNIQUE NOT NULL, text TEXT NOT NULL, kind TEXT NOT NULL,
  happened TEXT, until TEXT, state TEXT NOT NULL, source TEXT NOT NULL, message TEXT,
  created TEXT NOT NULL, updated TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS people(
  id TEXT PRIMARY KEY, name TEXT NOT NULL, relation TEXT NOT NULL DEFAULT '', created TEXT NOT NULL, updated TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS person_names(person TEXT NOT NULL, name TEXT NOT NULL, PRIMARY KEY(person,name));
CREATE TABLE IF NOT EXISTS person_facts(
  id TEXT PRIMARY KEY, person TEXT NOT NULL, field TEXT NOT NULL, value TEXT NOT NULL,
  since TEXT NOT NULL, until TEXT, state TEXT NOT NULL, source TEXT NOT NULL, message TEXT
);
CREATE INDEX IF NOT EXISTS facts_of ON person_facts(person,field);
CREATE TABLE IF NOT EXISTS person_links(a TEXT NOT NULL, b TEXT NOT NULL, relation TEXT NOT NULL, PRIMARY KEY(a,b));
-- Appointments and things to do, see commitments.rs. Times are local. `start` is the first of a repeating one,
-- `remind` minutes from `due`.
CREATE TABLE IF NOT EXISTS commitments(
  id TEXT PRIMARY KEY, title TEXT NOT NULL, kind TEXT NOT NULL, person TEXT, place TEXT,
  due TEXT, start TEXT, repeat TEXT, remind TEXT NOT NULL, state TEXT NOT NULL, message TEXT,
  created TEXT NOT NULL, updated TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS reminders(
  commitment TEXT NOT NULL, at TEXT NOT NULL, due TEXT NOT NULL, sent TEXT, message TEXT, PRIMARY KEY(commitment,at)
);
-- Work that the assistant handed to another AI, see works.rs. `id` is also its hidden room.
CREATE TABLE IF NOT EXISTS works(
  id TEXT PRIMARY KEY, title TEXT NOT NULL, program TEXT NOT NULL, model TEXT, effort TEXT, folder TEXT NOT NULL,
  room TEXT NOT NULL, message TEXT, state TEXT NOT NULL, result TEXT, begun TEXT NOT NULL, created TEXT NOT NULL, updated TEXT NOT NULL,
  told INTEGER NOT NULL DEFAULT 0, archived INTEGER
);
-- Voice calls, see spoken.rs. `id` is also the hidden room, `message` opens it from the chat.
CREATE TABLE IF NOT EXISTS calls(
  id TEXT PRIMARY KEY, title TEXT, begun TEXT NOT NULL, ended TEXT, seconds INTEGER, message TEXT
);
-- What the chat asked the foreman for, see foreman.rs, and the work that is done for it.
CREATE TABLE IF NOT EXISTS tasks(
  id TEXT PRIMARY KEY, title TEXT NOT NULL, room TEXT NOT NULL, message TEXT, state TEXT NOT NULL, result TEXT,
  created TEXT NOT NULL, updated TEXT NOT NULL, told INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS task_works(work TEXT PRIMARY KEY, task TEXT NOT NULL);
-- What the owner has to press a button for before it is done, see kit.rs.
CREATE TABLE IF NOT EXISTS actions(
  id TEXT PRIMARY KEY, room TEXT NOT NULL, message TEXT, title TEXT NOT NULL, what TEXT NOT NULL,
  state TEXT NOT NULL, result TEXT, told INTEGER NOT NULL DEFAULT 0, created TEXT NOT NULL, updated TEXT NOT NULL
);
-- The settings of the app, see prefs.rs. The empty device stands for all of them.
CREATE TABLE IF NOT EXISTS settings(
  device TEXT NOT NULL, key TEXT NOT NULL, value TEXT NOT NULL, updated TEXT NOT NULL, PRIMARY KEY(device,key)
);
-- `list` is what the app there can be set to, `node` its Tailscale device, `spoke` when the owner last wrote there.
CREATE TABLE IF NOT EXISTS setting_devices(
  id TEXT PRIMARY KEY, name TEXT NOT NULL, node TEXT, list TEXT NOT NULL, added TEXT NOT NULL, seen TEXT NOT NULL, spoke TEXT
);
-- What a change replaced, kept for 30 days.
CREATE TABLE IF NOT EXISTS knowledge_log(id INTEGER PRIMARY KEY, at TEXT NOT NULL, item TEXT NOT NULL, before TEXT NOT NULL);
-- Memories have their own seq as rowid, messages their negative seq.
CREATE VIRTUAL TABLE IF NOT EXISTS knowledge_index USING fts5(tokens, kind UNINDEXED);
-- Messages whose text the index does not have yet.
CREATE TABLE IF NOT EXISTS knowledge_stale(seq INTEGER PRIMARY KEY);
CREATE TRIGGER IF NOT EXISTS knowledge_new AFTER INSERT ON messages BEGIN
  INSERT OR IGNORE INTO knowledge_stale VALUES(new.seq);
END;
CREATE TRIGGER IF NOT EXISTS knowledge_edited AFTER UPDATE OF data ON messages
WHEN json_extract(old.data,'$.text') IS NOT json_extract(new.data,'$.text') BEGIN
  INSERT OR IGNORE INTO knowledge_stale VALUES(new.seq);
END;
