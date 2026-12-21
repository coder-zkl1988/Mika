"""Mobile workspace v1. Mount behind the same identity verifier as chat-history."""
import json
import re
import sqlite3
import unicodedata
from contextlib import closing
from http import HTTPStatus

PATH = '/api/v1/dsh/mobile-workspace'
MAX_BYTES = 3 * 1024 * 1024
MAX_INT = 2**63 - 1
COLLECTIONS = {'memories': 500, 'projects': 500, 'tasks': 50, 'skills': 256, 'threads': 4096}


def require(ok):
    if not ok:
        raise ValueError('Invalid workspace')


def integer(value):
    return type(value) is int and 0 <= value <= MAX_INT


def text(value, limit, *, utf16=False):
    return (isinstance(value, str) and value.strip() and
            (len(value.encode('utf-16-le')) // 2 if utf16 else len(value)) <= limit)


# Mirror the clients' conservative note filter and reject recognizable credentials in all free text.
PRIVATE_NOTE = re.compile(
    r'密码|密碼|口令|验证码|驗證碼|校验码|校驗碼|动态码|動態碼|安全码|安全碼|安全问题|安全問題|证件号|證件號|私钥|私鑰|密钥|金鑰|令牌|'
    r'(?<![a-z])(?:pass(?:word|code|wd)|api[ _-]?key|bearer|secret|authorization|cvv|cvc|otp|pin|verification\s*code|'
    r'one[- ]?time\s*code|security\s*(?:code|question)|access[ _-]?token)(?![a-z])|(?<![a-z])sk-[a-z0-9_-]{6,}|'
    r'eyJ[\w-]+\.[\w-]+\.|(?:[0-9][ -]?){13,}', re.I)
CREDENTIAL = re.compile(
    r'(?<![a-z])(?:sk-[a-z0-9_-]{6,}|AIza[\w-]{30,}|AQ\.[\w-]{20,}|gh[pousr]_[a-z0-9]{20,}|'
    r'bearer\s+[a-z0-9._~+/=-]{4,}|eyJ[\w-]+\.[\w-]+\.|(?:api[ _-]?key|access[ _-]?token|password|secret)\s*[:=]\s*\S+)|'
    r'(?:密码|密碼|验证码|驗證碼|动态码|動態碼)\s*[:：=是]?\s*\S{4,}', re.I)


def public(value, *, note=False):
    value = unicodedata.normalize('NFKC', value)
    return not CREDENTIAL.search(value) and not (note and PRIVATE_NOTE.search(value))


def skill_name(markdown):
    lines = markdown.removeprefix('\ufeff').replace('\r\n', '\n').split('\n')
    require(lines[0] == '---')
    name = None
    for i, line in enumerate(lines[1:], 1):
        if line.rstrip() == '---':
            require(any(part.strip() for part in lines[i + 1:]))
            return name
        key, sep, value = line.partition(':')
        if sep and key.strip() == 'name':
            name = value.strip()
            if len(name) >= 2 and name[0] in ('"', "'") and name[-1] == name[0]:
                name = name[1:-1]
    raise ValueError('Invalid skill')


def validate(doc):
    # Whitelist fields at every level: no server IDs for the owner, device credentials or script files.
    require(isinstance(doc, dict) and set(doc) == {'version', 'revision', 'data'})
    require(integer(doc['version']) and doc['version'] == 1 and integer(doc['revision']))
    data = doc['data']
    require(isinstance(data, dict) and data.keys() - {'persona'} == COLLECTIONS.keys())
    persona = data.get('persona')
    if persona is not None:
        require(isinstance(persona, dict) and set(persona) == {'nickname', 'prompt', 'base', 'emoji', 'length', 'progress'})
        name = persona['nickname']
        require(isinstance(name, str) and len(name) <= 16 and all(
            c in '-·・\u200c' or c.isspace() or unicodedata.category(c)[0] in 'LM' or
            unicodedata.category(c) == 'Nd' for c in name))
        require(isinstance(persona['prompt'], str) and len(persona['prompt'].encode('utf-16-le')) <= 8000)
        require(public(name) and public(persona['prompt']))
        require(persona['base'] in ('default', 'crisp', 'playful', 'warm'))
        require(all(persona[k] in ('less', 'default', 'more') for k in ('emoji', 'length', 'progress')))
    ids = {}
    for kind, limit in COLLECTIONS.items():
        rows = data[kind]
        require(isinstance(rows, list) and len(rows) <= limit)
        ids[kind] = set()
        for row in rows:
            require(isinstance(row, dict) and isinstance(row.get('id'), str))
            key = row['id']
            require(re.fullmatch('[A-Za-z0-9_-]{1,64}', key) and key not in ids[kind])
            ids[kind].add(key)
            if kind in ('memories', 'projects', 'skills'):
                require(integer(row.get('createdAt')))
            if kind in ('memories', 'projects'):
                require(integer(row.get('updatedAt')))
            if kind == 'memories':
                require(set(row) == {'id', 'kind', 'pinned', 'text', 'createdAt', 'updatedAt'})
                require(row['kind'] in ('fact', 'preference', 'procedure') and text(row['text'], 500))
                require(type(row['pinned']) is bool and public(row['text'], note=True))
            elif kind == 'projects':
                require(set(row) == {'id', 'name', 'createdAt', 'updatedAt'} and text(row['name'], 80, utf16=True))
                require(public(row['name']))
            elif kind == 'tasks':
                require(set(row) == {'id', 'title', 'text', 'fillIn'} and type(row['fillIn']) is bool)
                require(text(row['title'], 500) and text(row['text'], 8000))
                require(public(row['title']) and public(row['text']))
            elif kind == 'skills':
                require(set(row) == {'id', 'markdown', 'enabled', 'createdAt'} and type(row['enabled']) is bool)
                require(re.fullmatch('[a-z0-9]+(?:-[a-z0-9]+)*', key))
                require(text(row['markdown'], 262144) and len(row['markdown'].encode()) <= 262144)
                require(skill_name(row['markdown']) == key and public(row['markdown']))
            else:
                require(row.keys() - {'projectID'} == {'id', 'pinned', 'archived'} and re.fullmatch('[a-f0-9]{32}', key))
                require(type(row['pinned']) is bool and type(row['archived']) is bool)
                project = row.get('projectID')
                require(project is None or (isinstance(project, str) and project in ids['projects']))
                require(row['pinned'] or row['archived'] or project is not None)


def encode(value):
    return json.dumps(value, ensure_ascii=False, separators=(',', ':'), allow_nan=False).encode()


class WorkspaceStore:
    def __init__(self, path):
        self.path = path
        with closing(sqlite3.connect(path)) as db, db:
            db.execute('''CREATE TABLE IF NOT EXISTS mobile_workspace (
                tenant TEXT NOT NULL, user TEXT NOT NULL, revision INTEGER NOT NULL, payload BLOB NOT NULL,
                PRIMARY KEY (tenant, user))''')

    @staticmethod
    def _read(db, tenant, user):
        record = db.execute('SELECT revision, payload FROM mobile_workspace WHERE tenant=? AND user=?',
                            (tenant, user)).fetchone()
        if not record:
            return dict(version=1, revision=0, data=dict(persona=None, **{k: [] for k in COLLECTIONS}))
        return dict(version=1, revision=record[0], data=json.loads(record[1]))

    def read(self, tenant, user):
        with closing(sqlite3.connect(self.path)) as db:
            return self._read(db, tenant, user)

    def save(self, tenant, user, doc):
        validate(doc)
        payload = encode(doc['data'])
        require(len(encode(doc)) <= MAX_BYTES)
        # Hold the write lock from reading the current revision until committing the new one.
        with closing(sqlite3.connect(self.path)) as db, db:
            db.execute('BEGIN IMMEDIATE')
            current = self._read(db, tenant, user)
            if current['revision'] != doc['revision']:
                return dict(current, status='conflict')
            revision = current['revision'] + 1
            db.execute('''INSERT INTO mobile_workspace VALUES (?,?,?,?)
                          ON CONFLICT(tenant,user) DO UPDATE SET revision=excluded.revision, payload=excluded.payload''',
                       (tenant, user, revision, payload))
            return dict(version=1, revision=revision, status='saved', data=doc['data'])


def workspace_app(store, authenticate):
    """authenticate(environ) must verify the session and return (tenant_id, user_id) or None."""
    def app(env, start_response):
        def reply(code, value=None):
            body = encode(value if value is not None else {'error': HTTPStatus(code).phrase})
            start_response(f'{code} {HTTPStatus(code).phrase}', [('Content-Type', 'application/json'),
                           ('Content-Length', str(len(body))), ('Cache-Control', 'no-store')])
            return [body]

        if env.get('PATH_INFO') != PATH:
            return reply(404)
        owner = authenticate(env)
        if not isinstance(owner, tuple) or len(owner) != 2 or not all(text(k, 256) for k in owner):
            return reply(401)
        try:
            if env['REQUEST_METHOD'] == 'GET':
                return reply(200, store.read(*owner))
            if env['REQUEST_METHOD'] != 'POST':
                return reply(405)
            if env.get('CONTENT_TYPE', '').partition(';')[0].strip().lower() != 'application/json':
                return reply(415)
            length = int(env.get('CONTENT_LENGTH') or 0)
            if length > MAX_BYTES:
                return reply(413)
            require(length > 0)
            data = env['wsgi.input'].read(length)
            require(len(data) == length)
            return reply(200, store.save(*owner, json.loads(data.decode())))
        except (ValueError, RecursionError):
            return reply(400)
        except sqlite3.Error:
            return reply(503)
    return app
