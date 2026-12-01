#!/usr/bin/env node
// 仮のアプリアイコンを作る（todo.md 段階 10）。
//
// 絵柄が決まるまでのつなぎ。確定したら Assets.xcassets の PNG を差し替えるだけでよい。
// 外部の依存を増やさないよう、PNG は Node の zlib だけで組み立てる（spec 16.2）。
//
//   node tools/bin/make-icon.mjs ios/ReverbMeter/Assets.xcassets/AppIcon.appiconset/AppIcon.png

import { deflateSync } from 'node:zlib';
import { writeFileSync, mkdirSync } from 'node:fs';
import { dirname } from 'node:path';

const SIZE = 1024;

/** 背景。落ち着いた青。 */
const BACKGROUND = [0x1f, 0x4e, 0x79];
/** 音の広がりを表す弧の色。 */
const WAVE = [0xff, 0xff, 0xff];
/** 音源の点の色。 */
const SOURCE = [0xff, 0xd5, 0x4f];

/**
 * 画素を作る。中心から広がる 3 本の弧を描く。
 *
 * 小さく表示しても形が分かるよう、線は太めにする。
 *
 * @returns {Buffer} RGB の画素列（上から 1 行ずつ）
 */
function render() {
  const pixels = Buffer.alloc(SIZE * SIZE * 3);
  // 音源は左下寄り。そこから右上へ広がる形にする。
  const cx = SIZE * 0.3;
  const cy = SIZE * 0.72;
  const radii = [SIZE * 0.26, SIZE * 0.4, SIZE * 0.54];
  const thickness = SIZE * 0.045;
  const sourceRadius = SIZE * 0.075;

  for (let y = 0; y < SIZE; y += 1) {
    for (let x = 0; x < SIZE; x += 1) {
      const dx = x - cx;
      const dy = y - cy;
      const distance = Math.hypot(dx, dy);
      let color = BACKGROUND;

      if (distance <= sourceRadius) {
        color = SOURCE;
      } else {
        // 右上の 1/4 だけに弧を出す。全周だと的のように見えてしまう。
        const isUpperRight = dx > -distance * 0.2 && dy < distance * 0.2;
        if (isUpperRight) {
          for (const radius of radii) {
            if (Math.abs(distance - radius) <= thickness / 2) {
              color = WAVE;
              break;
            }
          }
        }
      }

      const offset = (y * SIZE + x) * 3;
      pixels[offset] = color[0];
      pixels[offset + 1] = color[1];
      pixels[offset + 2] = color[2];
    }
  }
  return pixels;
}

/** CRC-32 の表。PNG の各チャンクに要る。 */
const crcTable = (() => {
  const table = new Int32Array(256);
  for (let n = 0; n < 256; n += 1) {
    let c = n;
    for (let k = 0; k < 8; k += 1) {
      c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    }
    table[n] = c;
  }
  return table;
})();

/**
 * CRC-32 を計算する。
 *
 * @param {Buffer} buffer 対象
 * @returns {number} CRC-32
 */
function crc32(buffer) {
  let c = 0xffffffff;
  for (const byte of buffer) {
    c = crcTable[(c ^ byte) & 0xff] ^ (c >>> 8);
  }
  return (c ^ 0xffffffff) >>> 0;
}

/**
 * PNG のチャンクを組み立てる。
 *
 * @param {string} type 4 文字の種別
 * @param {Buffer} data 中身
 * @returns {Buffer} チャンク
 */
function chunk(type, data) {
  const length = Buffer.alloc(4);
  length.writeUInt32BE(data.length);
  const typeAndData = Buffer.concat([Buffer.from(type, 'ascii'), data]);
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(typeAndData));
  return Buffer.concat([length, typeAndData, crc]);
}

/**
 * RGB の画素列を PNG にする。
 *
 * @param {Buffer} pixels RGB の画素列
 * @returns {Buffer} PNG
 */
function encodePng(pixels) {
  const signature = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);

  const header = Buffer.alloc(13);
  header.writeUInt32BE(SIZE, 0);
  header.writeUInt32BE(SIZE, 4);
  header[8] = 8; // ビット深度
  header[9] = 2; // カラータイプ（トゥルーカラー）
  header[10] = 0; // 圧縮方式
  header[11] = 0; // フィルタ方式
  header[12] = 0; // インタレースなし

  // 各行の先頭にフィルタの種別（0 = なし）を置く決まり。
  const raw = Buffer.alloc(SIZE * (SIZE * 3 + 1));
  for (let y = 0; y < SIZE; y += 1) {
    raw[y * (SIZE * 3 + 1)] = 0;
    pixels.copy(raw, y * (SIZE * 3 + 1) + 1, y * SIZE * 3, (y + 1) * SIZE * 3);
  }

  return Buffer.concat([
    signature,
    chunk('IHDR', header),
    chunk('IDAT', deflateSync(raw, { level: 9 })),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}

const output = process.argv[2];
if (!output) {
  console.error('使い方: node tools/bin/make-icon.mjs <出力先の PNG>');
  process.exit(1);
}
mkdirSync(dirname(output), { recursive: true });
const png = encodePng(render());
writeFileSync(output, png);
console.log(`${output} を作った（${SIZE}x${SIZE}、${(png.length / 1024).toFixed(1)} KB）`);
