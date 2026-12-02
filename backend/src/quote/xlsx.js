const encoder = new TextEncoder();
const escape = value => String(value).replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f]/g, '')
  .replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
const crcTable = Uint32Array.from({ length: 256 }, (_, byte) => {
  for (let bit = 0; bit < 8; bit++) byte = (byte >>> 1) ^ (byte & 1 ? 0xedb88320 : 0);
  return byte >>> 0;
});

function zip(files) {
  const output = [], directory = [];
  let offset = 0, directorySize = 0;
  for (const [name, xml] of Object.entries(files)) {
    const bytes = encoder.encode(xml);
    const path = encoder.encode(name);
    let checksum = 0xffffffff;
    for (const byte of bytes) checksum = (checksum >>> 8) ^ crcTable[(checksum ^ byte) & 255];
    checksum = (checksum ^ 0xffffffff) >>> 0;
    const entry = Buffer.alloc(30);
    entry.writeUInt32LE(0x04034b50);
    entry.writeUInt16LE(20, 4);
    entry.writeUInt16LE(33, 12);
    entry.writeUInt32LE(checksum, 14);
    entry.writeUInt32LE(bytes.length, 18);
    entry.writeUInt32LE(bytes.length, 22);
    entry.writeUInt16LE(path.length, 26);
    const central = Buffer.alloc(46);
    central.writeUInt32LE(0x02014b50);
    central.writeUInt16LE(20, 4);
    entry.copy(central, 6, 4, 30);
    central.writeUInt32LE(offset, 42);
    output.push(entry, path, bytes);
    directory.push(central, path);
    offset += entry.length + path.length + bytes.length;
    directorySize += central.length + path.length;
  }
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50);
  const count = Object.keys(files).length;
  end.writeUInt16LE(count, 8);
  end.writeUInt16LE(count, 10);
  end.writeUInt32LE(directorySize, 12);
  end.writeUInt32LE(offset, 16);
  return Buffer.concat([...output, ...directory, end]);
}

const excelQuantity = value => value.replace('.', '').replace(/^0+/, '').length <= 15 ? Number(value) : value;

export function quoteWorkbook(snapshot) {
  const { result, number, validUntil, name, contact, phone } = snapshot;
  const rows = [
    ['报价单', name, number], ['联系人', contact ?? '', '联系电话', phone ?? ''], ['有效期', validUntil],
    ['显示宽 (mm)', excelQuantity(result.screen.widthMm), '显示高 (mm)', excelQuantity(result.screen.heightMm)],
    ['品项', '规格', 'SKU', '数量', '单位', '未税单价 (分)', '未税金额 (分)'],
    ...result.items.map(item => [item.name, item.specification, item.sku ?? '', excelQuantity(item.quantity), item.unit,
      item.unitPriceFen, item.amountFen]),
    ['未税小计 (分)', result.summary.subtotalFen],
    ['税额 (分)', result.summary.taxFen],
    ['含税合计 (分)', result.summary.totalFen],
    ['含税均价 (分/㎡)', result.summary.averageFenPerM2],
  ];
  if (result.issues?.some(issue => issue.code === 'ESTIMATED_EQUIPMENT')) {
    rows.push(['电源或控制设备按目录参数估算，施工前请核对实际配置。']);
  }
  const sheet = rows.map((row, i) => '<row r="' + (i + 1) + '">' + row.map((value, j) => {
    const ref = String.fromCharCode(65 + j) + (i + 1);
    return typeof value === 'number' ? `<c r="${ref}"><v>${value}</v></c>` :
      `<c r="${ref}" t="inlineStr"><is><t xml:space="preserve">${escape(value ?? '')}</t></is></c>`;
  }).join('') + '</row>').join('');
  const header = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
  const spreadsheet = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  const relationships = 'http://schemas.openxmlformats.org/package/2006/relationships';
  const office = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  return zip({
    '[Content_Types].xml': header + '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>',
    '_rels/.rels': header + `<Relationships xmlns="${relationships}"><Relationship Id="rId1" Type="${office}/officeDocument" Target="xl/workbook.xml"/></Relationships>`,
    'xl/workbook.xml': header + `<workbook xmlns="${spreadsheet}" xmlns:r="${office}"><sheets><sheet name="报价" sheetId="1" r:id="rId1"/></sheets></workbook>`,
    'xl/_rels/workbook.xml.rels': header + `<Relationships xmlns="${relationships}"><Relationship Id="rId1" Type="${office}/worksheet" Target="worksheets/sheet1.xml"/></Relationships>`,
    'xl/worksheets/sheet1.xml': header + `<worksheet xmlns="${spreadsheet}"><sheetData>${sheet}</sheetData></worksheet>`,
  });
}
