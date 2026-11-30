/**
 * Apps Script のコードを手元で動かすための土台（spec 13.3、16.1）。
 *
 * Apps Script は `src/*.js` を 1 つのグローバル空間へ順に読み込み、`require` は
 * 使えない。ここでは `vm` で同じことをし、`SpreadsheetApp` などのグローバルを
 * メモリ上の偽物に差し替える。本番のコードはバンドルせずそのまま読み込む。
 */

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const crypto = require('node:crypto');

/** 読み込む順。Apps Script と同じく、前のファイルの関数しか参照できない。 */
const SOURCE_FILES = [
  'config.js',
  'responses.js',
  'ledger.js',
  'log.js',
  'codes.js',
  'storage.js',
  'upload.js',
  'deletion.js',
  'setup.js',
  'main.js',
];

const SOURCE_DIR = path.join(__dirname, '..', 'src');

/** 偽のスプレッドシート。シートは文字列の二次元配列で持つ。 */
class FakeSheet {
  constructor(name) {
    this.name = name;
    this.rows = [];
    this.frozenRows = 0;
  }

  getLastRow() {
    return this.rows.length;
  }

  appendRow(values) {
    this.rows.push(values.slice());
  }

  setFrozenRows(count) {
    this.frozenRows = count;
  }

  getRange(row, column, numRows, numColumns) {
    const sheet = this;
    return {
      getValues() {
        const values = [];
        for (let index = 0; index < numRows; index += 1) {
          const source = sheet.rows[row - 1 + index] || [];
          const line = [];
          for (let offset = 0; offset < numColumns; offset += 1) {
            const value = source[column - 1 + offset];
            line.push(value === undefined ? '' : value);
          }
          values.push(line);
        }
        return values;
      },
      setValues(values) {
        values.forEach((line, index) => {
          const target = row - 1 + index;
          while (sheet.rows.length <= target) {
            sheet.rows.push([]);
          }
          line.forEach((value, offset) => {
            sheet.rows[target][column - 1 + offset] = value;
          });
        });
      },
    };
  }
}

/** 偽のスプレッドシート本体。 */
class FakeSpreadsheet {
  constructor() {
    this.sheets = new Map();
  }

  getSheetByName(name) {
    return this.sheets.get(name) || null;
  }

  insertSheet(name) {
    const sheet = new FakeSheet(name);
    this.sheets.set(name, sheet);
    return sheet;
  }
}

/** 偽の Drive フォルダ。 */
class FakeFolder {
  constructor(name, path) {
    this.name = name;
    this.path = path;
    this.folders = new Map();
    this.files = new Map();
  }

  getName() {
    return this.name;
  }

  getFoldersByName(name) {
    return iterator(this.folders.has(name) ? [this.folders.get(name)] : []);
  }

  createFolder(name) {
    const folder = new FakeFolder(name, `${this.path}/${name}`);
    this.folders.set(name, folder);
    return folder;
  }

  getFilesByName(name) {
    return iterator(this.files.has(name) ? [this.files.get(name)] : []);
  }

  createFile(blob) {
    const file = {
      id: `file-${this.path}/${blob.name}`,
      name: blob.name,
      bytes: blob.bytes,
      contentType: blob.contentType,
      getId() {
        return this.id;
      },
      setContent(text) {
        this.bytes = Array.from(Buffer.from(text, 'utf8'));
      },
    };
    this.files.set(blob.name, file);
    return file;
  }
}

/**
 * Apps Script の反復子の形にする。
 *
 * @param {Array} items 中身
 * @returns {Object} `hasNext` と `next` を持つ反復子
 */
function iterator(items) {
  let index = 0;
  return {
    hasNext() {
      return index < items.length;
    },
    next() {
      index += 1;
      return items[index - 1];
    },
  };
}

/**
 * Apps Script のグローバルを備えた実行環境を作る。
 *
 * @param {Object} [options] 設定
 * @param {Object} [options.properties] スクリプトプロパティ
 * @param {boolean} [options.verbose] Apps Script 側のログを表示するか
 * @returns {Object} `context`（グローバル）、`spreadsheet`、`root`（Drive のルート）
 */
function createEnvironment(options) {
  const settings = options || {};
  const properties = Object.assign(
    { ROOT_FOLDER_ID: 'root-folder', SPREADSHEET_ID: 'ledger-sheet' },
    settings.properties || {}
  );
  const spreadsheet = new FakeSpreadsheet();
  const root = new FakeFolder('ROOT', 'ROOT');
  const cache = new Map();
  const lock = { held: false, acquired: 0 };

  // Apps Script のログはテストの出力を埋めるので、既定では捨てる。
  // 調べたいときは createEnvironment({ verbose: true }) にする。
  const quiet = () => {};
  const context = {
    console: settings.verbose ? console : { log: quiet, error: quiet, warn: quiet },
    PropertiesService: {
      getScriptProperties: () => ({
        getProperty: (key) => (key in properties ? properties[key] : null),
      }),
    },
    SpreadsheetApp: {
      openById: (id) => {
        if (id !== properties.SPREADSHEET_ID) {
          throw new Error(`知らないスプレッドシート: ${id}`);
        }
        return spreadsheet;
      },
    },
    DriveApp: {
      getFolderById: (id) => {
        if (id !== properties.ROOT_FOLDER_ID) {
          throw new Error(`知らないフォルダ: ${id}`);
        }
        return root;
      },
    },
    CacheService: {
      getScriptCache: () => ({
        get: (key) => (cache.has(key) ? cache.get(key) : null),
        put: (key, value) => cache.set(key, value),
      }),
    },
    LockService: {
      getScriptLock: () => ({
        waitLock: () => {
          if (lock.held) {
            throw new Error('ロックを取得できません');
          }
          lock.held = true;
          lock.acquired += 1;
        },
        releaseLock: () => {
          lock.held = false;
        },
      }),
    },
    ContentService: {
      MimeType: { JSON: 'application/json' },
      createTextOutput: (text) => ({
        text: text,
        mimeType: null,
        setMimeType(type) {
          this.mimeType = type;
          return this;
        },
        getContent() {
          return this.text;
        },
      }),
    },
    Utilities: {
      DigestAlgorithm: { SHA_256: 'SHA_256' },
      base64Decode: (data) => {
        const buffer = Buffer.from(String(data), 'base64');
        // Apps Script は符号付きのバイトを返す。
        return Array.from(buffer).map((byte) => (byte > 127 ? byte - 256 : byte));
      },
      base64Encode: (bytes) => Buffer.from(toUnsigned(bytes)).toString('base64'),
      computeDigest: (algorithm, bytes) => {
        const digest = crypto
          .createHash('sha256')
          .update(Buffer.from(toUnsigned(bytes)))
          .digest();
        return Array.from(digest).map((byte) => (byte > 127 ? byte - 256 : byte));
      },
      newBlob: (content, contentType, name) => ({
        bytes: typeof content === 'string' ? Array.from(Buffer.from(content, 'utf8')) : content,
        contentType: contentType,
        name: name,
        getBytes() {
          return this.bytes;
        },
      }),
      formatDate: (date) => date.toISOString(),
    },
  };
  context.globalThis = context;

  vm.createContext(context);
  SOURCE_FILES.forEach((file) => {
    const source = fs.readFileSync(path.join(SOURCE_DIR, file), 'utf8');
    vm.runInContext(source, context, { filename: file });
  });

  return { context: context, spreadsheet: spreadsheet, root: root, lock: lock };
}

/**
 * 符号付きのバイト列を 0〜255 に直す。
 *
 * @param {number[]} bytes バイト列
 * @returns {number[]} 0〜255 のバイト列
 */
function toUnsigned(bytes) {
  return bytes.map((byte) => (byte + 256) % 256);
}

/**
 * 台帳を初期化し、参加コードを登録した環境を作る。
 *
 * @param {Object[]} [codes] 参加コード（`{ code, facilityName, active }`）
 * @returns {Object} `createEnvironment` の戻り値
 */
function createReadyEnvironment(codes) {
  const environment = createEnvironment();
  environment.context.initializeLedger();
  const rows = codes || [{ code: 'ABC123', facilityName: 'テスト保育園', active: true }];
  rows.forEach((row) => {
    environment.context.appendLedgerRow('参加コード', {
      code: row.code,
      facility_name: row.facilityName,
      prefecture: '千葉県',
      city: '習志野市',
      active: row.active,
      note: '',
    });
  });
  return environment;
}

/**
 * シートの中身を列見出しをキーにしたオブジェクトの配列で返す。
 *
 * @param {Object} environment 実行環境
 * @param {string} name シート名
 * @returns {Object[]} 行ごとのオブジェクト
 */
function rowsOf(environment, name) {
  return environment.context.readLedgerRows(name);
}

/**
 * Base64 と SHA-256 を付けたファイルの要求を作る。
 *
 * @param {Object} fields 要求の項目
 * @param {string|Buffer} content ファイルの中身
 * @returns {Object} 要求
 */
function fileRequest(fields, content) {
  const buffer = Buffer.isBuffer(content) ? content : Buffer.from(content, 'utf8');
  return Object.assign(
    {
      action: 'uploadFile',
      code: 'ABC123',
      session_id: '11111111-2222-3333-4444-555555555555',
      room_id: '99999999-8888-7777-6666-555555555555',
      room_name: 'さくら組',
      upload_id: 'upload-1',
      file_name: 'ABC123_11111111_noise.wav',
      content_type: 'audio/wav',
      sha256: crypto.createHash('sha256').update(buffer).digest('hex'),
      data_base64: buffer.toString('base64'),
    },
    fields || {}
  );
}

module.exports = {
  createEnvironment,
  createReadyEnvironment,
  rowsOf,
  fileRequest,
  SOURCE_FILES,
};
