-- Table definitions from DatabaseService._onCreate at v1.0.0 (01dc1ae4).
PRAGMA user_version = 3;
CREATE TABLE books (
  book_url TEXT PRIMARY KEY,
  toc_url TEXT NOT NULL DEFAULT '',
  origin TEXT NOT NULL DEFAULT 'local',
  origin_name TEXT NOT NULL DEFAULT '',
  name TEXT NOT NULL DEFAULT '',
  author TEXT NOT NULL DEFAULT '',
  kind TEXT,
  custom_tag TEXT,
  cover_url TEXT,
  custom_cover_url TEXT,
  intro TEXT,
  custom_intro TEXT,
  charset TEXT,
  type INTEGER NOT NULL DEFAULT 0,
  group_id INTEGER NOT NULL DEFAULT 0,
  latest_chapter_title TEXT,
  latest_chapter_time INTEGER NOT NULL DEFAULT 0,
  last_check_time INTEGER NOT NULL DEFAULT 0,
  last_check_count INTEGER NOT NULL DEFAULT 0,
  total_chapter_num INTEGER NOT NULL DEFAULT 0,
  dur_chapter_title TEXT,
  dur_chapter_index INTEGER NOT NULL DEFAULT 0,
  dur_chapter_pos INTEGER NOT NULL DEFAULT 0,
  dur_chapter_time INTEGER NOT NULL DEFAULT 0,
  can_update INTEGER NOT NULL DEFAULT 1,
  order_num INTEGER NOT NULL DEFAULT 0,
  use_replacement INTEGER NOT NULL DEFAULT 1,
  last_sync_time INTEGER NOT NULL DEFAULT 0,
  variable TEXT
)
;
CREATE TABLE book_chapters (
  book_url TEXT NOT NULL,
  url TEXT NOT NULL,
  title TEXT NOT NULL,
  index_num INTEGER NOT NULL,
  chapter_size INTEGER NOT NULL DEFAULT 0,
  is_cached INTEGER NOT NULL DEFAULT 0,
  is_volume INTEGER NOT NULL DEFAULT 0,
  base_url TEXT NOT NULL DEFAULT '',
  is_vip INTEGER NOT NULL DEFAULT 0,
  is_pay INTEGER NOT NULL DEFAULT 0,
  resource_url TEXT,
  tag TEXT,
  time INTEGER,
  word_count TEXT,
  start INTEGER,
  end INTEGER,
  start_fragment_id TEXT,
  end_fragment_id TEXT,
  variable TEXT,
  PRIMARY KEY (book_url, index_num),
  FOREIGN KEY (book_url) REFERENCES books (book_url) ON DELETE CASCADE
)
;
CREATE TABLE book_sources (
  book_source_url TEXT PRIMARY KEY,
  book_source_name TEXT NOT NULL,
  book_source_group TEXT,
  book_source_type INTEGER NOT NULL DEFAULT 0,
  book_url_pattern TEXT,
  custom_order INTEGER NOT NULL DEFAULT 0,
  enabled INTEGER NOT NULL DEFAULT 1,
  enabled_explore INTEGER NOT NULL DEFAULT 1,
  js_lib TEXT,
  enabled_cookie_jar INTEGER NOT NULL DEFAULT 1,
  concurrent_rate TEXT,
  weight INTEGER NOT NULL DEFAULT 0,
  respond_time INTEGER NOT NULL DEFAULT 5000,
  book_source_comment TEXT,
  last_update_time INTEGER NOT NULL DEFAULT 0,
  variable_comment TEXT,
  variable TEXT,
  header TEXT,
  login_url TEXT,
  login_ui TEXT,
  login_check_js TEXT,
  cover_decode_js TEXT,
  search_url TEXT,
  explore_url TEXT,
  explore_screen TEXT,
  rule_search TEXT,
  rule_explore TEXT,
  rule_book_info TEXT,
  rule_toc TEXT,
  rule_content TEXT
)
;
CREATE TABLE config (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL
)
;
CREATE TABLE reading_progress (
  book_url TEXT PRIMARY KEY,
  chapter_index INTEGER NOT NULL DEFAULT 0,
  page_index INTEGER NOT NULL DEFAULT 0,
  character_index INTEGER NOT NULL DEFAULT 0,
  progress REAL NOT NULL DEFAULT 0.0,
  last_read_time INTEGER NOT NULL DEFAULT 0,
  total_read_time INTEGER NOT NULL DEFAULT 0
)
;
CREATE TABLE book_groups (
  group_id INTEGER PRIMARY KEY,
  group_name TEXT NOT NULL DEFAULT '',
  cover TEXT,
  order_num INTEGER NOT NULL DEFAULT 0,
  enable_refresh INTEGER NOT NULL DEFAULT 1,
  show INTEGER NOT NULL DEFAULT 1,
  book_sort INTEGER NOT NULL DEFAULT -1
)
;
CREATE TABLE bookmarks (
  time INTEGER PRIMARY KEY,
  book_name TEXT NOT NULL DEFAULT '',
  book_author TEXT NOT NULL DEFAULT '',
  chapter_index INTEGER NOT NULL DEFAULT 0,
  chapter_pos INTEGER NOT NULL DEFAULT 0,
  chapter_name TEXT NOT NULL DEFAULT '',
  book_text TEXT NOT NULL DEFAULT '',
  content TEXT NOT NULL DEFAULT ''
)
;
CREATE TABLE replace_rules (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL DEFAULT '',
  "group" TEXT,
  pattern TEXT NOT NULL DEFAULT '',
  replacement TEXT NOT NULL DEFAULT '',
  is_enabled INTEGER NOT NULL DEFAULT 1,
  is_regex INTEGER NOT NULL DEFAULT 1,
  scope TEXT,
  sort_order INTEGER NOT NULL DEFAULT 0,
  time INTEGER NOT NULL DEFAULT 0
)
;
CREATE TABLE rss_sources (
  source_url TEXT PRIMARY KEY,
  source_name TEXT NOT NULL DEFAULT '',
  source_icon TEXT NOT NULL DEFAULT '',
  source_group TEXT,
  source_comment TEXT,
  enabled INTEGER NOT NULL DEFAULT 1,
  variable_comment TEXT,
  js_lib TEXT,
  enabled_cookie_jar INTEGER NOT NULL DEFAULT 1,
  concurrent_rate TEXT,
  header TEXT,
  login_url TEXT,
  login_ui TEXT,
  login_check_js TEXT,
  cover_decode_js TEXT,
  sort_url TEXT,
  single_url INTEGER NOT NULL DEFAULT 0,
  article_style INTEGER NOT NULL DEFAULT 0,
  rule_articles TEXT,
  rule_next_page TEXT,
  rule_title TEXT,
  rule_pub_date TEXT,
  rule_description TEXT,
  rule_image TEXT,
  rule_link TEXT,
  rule_content TEXT,
  content_whitelist TEXT,
  content_blacklist TEXT,
  should_override_url_loading TEXT,
  style TEXT,
  enable_js INTEGER NOT NULL DEFAULT 1,
  load_with_base_url INTEGER NOT NULL DEFAULT 1,
  inject_js TEXT,
  content_render_mode INTEGER NOT NULL DEFAULT 0,
  last_update_time INTEGER NOT NULL DEFAULT 0,
  custom_order INTEGER NOT NULL DEFAULT 0
)
;
CREATE TABLE rss_articles (
  origin TEXT NOT NULL,
  link TEXT NOT NULL,
  sort TEXT NOT NULL DEFAULT '',
  title TEXT NOT NULL DEFAULT '',
  order_num INTEGER NOT NULL DEFAULT 0,
  pub_date TEXT,
  description TEXT,
  content TEXT,
  image TEXT,
  group_name TEXT NOT NULL DEFAULT '默认分组',
  read INTEGER NOT NULL DEFAULT 0,
  variable TEXT,
  PRIMARY KEY (origin, link)
)
;
CREATE TABLE rss_stars (
  origin TEXT NOT NULL,
  link TEXT NOT NULL,
  sort TEXT NOT NULL DEFAULT '',
  title TEXT NOT NULL DEFAULT '',
  star_time INTEGER NOT NULL,
  pub_date TEXT,
  description TEXT,
  content TEXT,
  image TEXT,
  group_name TEXT NOT NULL DEFAULT '默认分组',
  variable TEXT,
  PRIMARY KEY (origin, link)
)
;
CREATE TABLE rss_read_records (
  record TEXT PRIMARY KEY,
  read_time INTEGER NOT NULL
)
;
CREATE TABLE search_books (
  book_url TEXT NOT NULL,
  origin TEXT NOT NULL,
  name TEXT NOT NULL DEFAULT '',
  author TEXT NOT NULL DEFAULT '',
  kind TEXT,
  origin_name TEXT NOT NULL DEFAULT '',
  cover_url TEXT,
  intro TEXT,
  word_count TEXT,
  latest_chapter_title TEXT,
  toc_url TEXT,
  time INTEGER NOT NULL,
  type INTEGER NOT NULL DEFAULT 0,
  origin_order INTEGER NOT NULL DEFAULT 0,
  variable TEXT,
  PRIMARY KEY (book_url, origin)
)
;
CREATE TABLE search_keywords (
  word TEXT PRIMARY KEY,
  usage INTEGER NOT NULL DEFAULT 1,
  last_use_time INTEGER NOT NULL
)
;
CREATE TABLE caches (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL,
  deadline INTEGER NOT NULL DEFAULT 0
)
;
CREATE TABLE txt_toc_rules (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL DEFAULT '',
  rule TEXT NOT NULL DEFAULT '',
  serialNumber INTEGER NOT NULL DEFAULT 0,
  enable INTEGER NOT NULL DEFAULT 1
)
;
CREATE TABLE read_records (
  device_id TEXT NOT NULL,
  book_name TEXT NOT NULL,
  book_author TEXT NOT NULL DEFAULT '',
  read_time INTEGER NOT NULL,
  PRIMARY KEY (device_id, book_name, book_author)
)
;
CREATE TABLE http_tts (
  id INTEGER PRIMARY KEY,
  name TEXT NOT NULL DEFAULT '',
  url TEXT NOT NULL DEFAULT '',
  content_type TEXT,
  concurrent_rate TEXT,
  enabled INTEGER NOT NULL DEFAULT 1,
  enable_dic TEXT,
  last_update_time INTEGER NOT NULL DEFAULT 0
)
;
CREATE TABLE dict_rules (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL DEFAULT '',
  url TEXT NOT NULL DEFAULT '',
  enabled INTEGER NOT NULL DEFAULT 1,
  rule_type INTEGER NOT NULL DEFAULT 0,
  last_update_time INTEGER NOT NULL DEFAULT 0
)
;
CREATE TABLE keyboard_assists (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  type INTEGER NOT NULL DEFAULT 0,
  key TEXT NOT NULL DEFAULT '',
  value TEXT NOT NULL DEFAULT '',
  serial_no INTEGER NOT NULL DEFAULT 0
)
;
CREATE TABLE servers (
  id INTEGER PRIMARY KEY,
  name TEXT NOT NULL DEFAULT '',
  host TEXT NOT NULL DEFAULT '',
  port INTEGER NOT NULL DEFAULT 0,
  account TEXT,
  password TEXT,
  is_local INTEGER NOT NULL DEFAULT 1,
  last_update_time INTEGER NOT NULL DEFAULT 0
)
;
CREATE TABLE rule_subscriptions (
  id INTEGER PRIMARY KEY,
  name TEXT NOT NULL DEFAULT '',
  url TEXT NOT NULL DEFAULT '',
  type INTEGER NOT NULL DEFAULT 0,
  custom_order INTEGER NOT NULL DEFAULT 0,
  auto_update INTEGER NOT NULL DEFAULT 0,
  last_update INTEGER NOT NULL,
  update_interval INTEGER NOT NULL DEFAULT 24,
  version TEXT,
  rule_count INTEGER NOT NULL DEFAULT 0,
  status INTEGER NOT NULL DEFAULT 0,
  last_error TEXT
)
;
CREATE TABLE text_annotations (
  id INTEGER PRIMARY KEY,
  book_url TEXT NOT NULL,
  book_name TEXT NOT NULL DEFAULT '',
  book_author TEXT NOT NULL DEFAULT '',
  chapter_index INTEGER NOT NULL,
  chapter_name TEXT NOT NULL DEFAULT '',
  start_offset INTEGER NOT NULL,
  end_offset INTEGER NOT NULL,
  selected_text TEXT NOT NULL DEFAULT '',
  note TEXT NOT NULL DEFAULT '',
  annotation_type INTEGER NOT NULL DEFAULT 0,
  color TEXT NOT NULL DEFAULT '#FF5722',
  create_time INTEGER NOT NULL,
  update_time INTEGER NOT NULL
)
;
CREATE TABLE reading_stats (
  book_url TEXT PRIMARY KEY,
  total_read_time INTEGER NOT NULL DEFAULT 0,
  today_read_time INTEGER NOT NULL DEFAULT 0,
  last_read_date INTEGER,
  read_speed INTEGER NOT NULL DEFAULT 0,
  read_chapters INTEGER NOT NULL DEFAULT 0
)
;
CREATE TABLE IF NOT EXISTS cookies (
  url TEXT PRIMARY KEY,
  cookie TEXT NOT NULL DEFAULT '',
  updated_at INTEGER NOT NULL DEFAULT 0
)
;
