const escapeCell = (value) => {
  const text = String(value ?? '');
  return `"${text.replaceAll('"', '""')}"`;
};

export const exportCsv = (rows, fileName) => {
  if (!rows.length) return;
  const headers = Object.keys(rows[0]);
  const lines = [
    headers.join(','),
    ...rows.map((row) => headers.map((key) => escapeCell(row[key])).join(',')),
  ];
  const blob = new Blob([lines.join('\n')], { type: 'text/csv;charset=utf-8;' });
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = url;
  link.download = fileName;
  link.click();
  URL.revokeObjectURL(url);
};

export const exportPdf = (title, rows) => {
  if (!rows.length) return;
  const content = [
    title,
    '',
    ...rows.map((row) => Object.entries(row).map(([k, v]) => `${k}: ${v}`).join(' | ')),
  ].join('\n');
  const popup = window.open('', '_blank');
  if (!popup) return;
  popup.document.write(`<pre>${content}</pre>`);
  popup.document.close();
  popup.focus();
  popup.print();
};

export const exportXlsx = (rows, fileName) => {
  if (!rows.length) return;
  // Fallback: generate CSV content and keep xlsx filename.
  const headers = Object.keys(rows[0]);
  const lines = [
    headers.join(','),
    ...rows.map((row) => headers.map((key) => escapeCell(row[key])).join(',')),
  ];
  const blob = new Blob([lines.join('\n')], { type: 'text/csv;charset=utf-8;' });
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = url;
  link.download = fileName;
  link.click();
  URL.revokeObjectURL(url);
};
