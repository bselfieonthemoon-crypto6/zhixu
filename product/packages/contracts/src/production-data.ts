// @ts-nocheck
// 尺码表及成衣建议规则摘自原生产单，未包含识别提示词。
var CHART_SOURCE = "\u7528\u6237\u63D0\u4F9B\u7684\u51C0\u4EBA\u4F53\u5C3A\u5BF8\u8868\uFF08\u672A\u6838\u9A8C\u4E3A\u5E73\u53F0\u73B0\u884C\u5B98\u65B9\u6807\u51C6\uFF09";
var row = (size, us, bust = null, waist = null, hip = null, shoulder = null, height = null, weight = null) => ({
  size,
  us,
  bust,
  waist,
  hip,
  shoulder,
  height,
  weight
});
var SIZE_CHARTS = [
  {
    id: "regular",
    label: "\u5E38\u89C4\u5973\u88C5",
    baseSize: "S",
    rows: [
      row("XXS", "0", 80, 60, 86, 36, "160\u2013165", "40\u201345"),
      row("XS", "2", 84, 64, 90, 37, "160\u2013165", "40\u201345"),
      row("S", "4", 88, 68, 94, 38, "165\u2013170", "45\u201350"),
      row("M", "6", 92, 72, 98, 39, "170\u2013175", "55\u201360"),
      row("L", "8/10", 98, 78, 104, 40.5, "175\u2013180", "60\u201365"),
      row("XL", "12", 104, 84, 110, 42, "175\u2013180", "65\u201370"),
      row("XXL", "14", 110, 90, 116, 43.5, "180\u2013185", "70\u201375")
    ]
  },
  {
    id: "extended",
    label: "\u5927\u7801\u5973\u88C5",
    baseSize: "1XL",
    rows: [
      row("0XL", "12", 104, 89, 114, 39, "160\u2013165"),
      row("1XL", "14", 110, 95, 120, 40.5, "165\u2013170"),
      row("2XL", "16", 116, 101, 126, 42, "170\u2013175"),
      row("3XL", "18", 122, 107, 132, 43.5, "175\u2013180"),
      row("4XL", "20", 128, 113, 138, 45, "175\u2013180"),
      row("5XL", "22", 134, 119, 144, 46.5, "180\u2013185"),
      row("6XL", "24", 140, 125, 150, 48, "180\u2013185"),
      row("7XL", "26", 146, 131, 156, 49.5, "185\u2013195"),
      row("8XL", "28", 152, 137, 162, 51, "185\u2013195"),
      row("9XL", "30", 158, 143, 168, 52.5, "185\u2013195")
    ]
  },
  {
    id: "petite",
    label: "Petite \u5973\u88C5",
    baseSize: "Petite XS",
    rows: [
      row("Petite XXS", "0", 78, 59, 85, 36, "150"),
      row("Petite XS", "2", 82, 63, 89, 37, "155"),
      row("Petite S", "4", 86, 67, 93, 38, "155"),
      row("Petite M", "6", 90, 71, 97, 39, "160"),
      row("Petite L", "8/10", 94, 75, 101, 40, "160")
    ]
  },
  {
    id: "asian",
    label: "AsianFit \u4E9A\u6D32\u7801",
    baseSize: "Asian M",
    rows: [
      row("Asian S", "0", 80, 64, 88),
      row("Asian M", "2", 84, 68, 92),
      row("Asian L", "4", 88, 72, 96),
      row("Asian XL", "6", 92, 76, 100),
      row("Asian XXL", "8", 96, 80, 104)
    ]
  },
  {
    id: "plus",
    label: "Plus \u5927\u7801",
    baseSize: "Plus 1XL",
    rows: [
      row("Plus 1XL", "14/16", 112, 96, 122),
      row("Plus 2XL", "18/20", 122, 106, 132),
      row("Plus 3XL", "22/24", 132, 116, 142),
      row("Plus 4XL", "26", 142, 126, 152),
      row("Plus 5XL", "28", 152, 136, 162),
      row("Plus 6XL", "30", 162, 146, 172)
    ]
  },
  {
    id: "denim",
    label: "\u5973\u88C5\u725B\u4ED4\u88E4",
    baseSize: "27",
    rows: [
      row("24", "", null, 60.5, 85.5),
      row("25", "", null, 63, 88),
      row("26", "", null, 65.5, 90.5),
      row("27", "", null, 68, 93),
      row("28", "", null, 70.5, 95.5),
      row("29", "", null, 73, 98),
      row("30", "", null, 75.5, 100.5),
      row("31", "", null, 78, 103),
      row("32", "", null, 80.5, 105.5),
      row("33", "", null, 83, 108)
    ]
  }
];

// production.js
var CATEGORIES = { top: "\u4E0A\u88C5", outer: "\u5916\u5957", dress: "\u8FDE\u8863\u88D9", skirt: "\u534A\u88D9", trousers: "\u88E4\u88C5" };
var FITS = { slim: "\u5408\u4F53", regular: "\u5E38\u89C4", loose: "\u5BBD\u677E" };
var SLEEVES = { none: "\u65E0\u8896", short: "\u77ED\u8896", long: "\u957F\u8896" };
var LENGTHS = { short: "\u77ED\u6B3E", regular: "\u5E38\u89C4\u957F\u5EA6", long: "\u957F\u6B3E" };
var day = () => new Intl.DateTimeFormat("sv-SE", { timeZone: "Asia/Shanghai", year: "numeric", month: "2-digit", day: "2-digit" }).format(/* @__PURE__ */ new Date());
var makeId = (prefix) => `${prefix}-${day().replaceAll("-", "")}-${(globalThis.crypto?.randomUUID?.() || Math.random().toString(36).slice(2)).slice(0, 6).toUpperCase()}`;
var clone = (x) => JSON.parse(JSON.stringify(x));
var sourceKey = (form) => JSON.stringify(form);
var productionKey = (p) => p ? JSON.stringify({ id: p.id, source: p.sourceKey, dimensions: p.dimensions }) : "";
var round = (n) => Math.round(n * 10) / 10;
function initialProductionState() {
  return { form: { image: "", back: "", customer: "", contact: "", code: "", name: "", chartId: "regular", sizes: ["S"], category: "top", fit: "regular", sleeve: "long", length: "regular", referenceHeight: "165", ease: { bust: "8", waist: "6", hip: "6", shoulder: "1" }, colors: "", material: "", craft: "", notes: "", analysis: null }, production: null, confirmedKey: "", orderDraft: { number: makeId("DD"), supplier: "", deadline: "", notes: "", rows: [] }, order: null };
}
// The source page applies recognition only to fields left untouched while the request ran.
const FIT_EASE = { slim: { bust: "4", waist: "2", hip: "4", shoulder: "0" }, regular: { bust: "8", waist: "6", hip: "6", shoulder: "1" }, loose: { bust: "16", waist: "12", hip: "12", shoulder: "3" } };
function mergeGarmentAnalysis(form, captured, facts, revisions = {}, capturedRevisions = {}) {
  const untouched = (key) => (revisions[key] || 0) === (capturedRevisions[key] || 0);
  const changes = {};
  for (const [key, fact] of [["name", "name"], ["colors", "color"], ["material", "material"], ["craft", "craft"]]) if (untouched(key) && !form[key]) changes[key] = facts[fact];
  for (const key of ["category", "fit", "sleeve", "length"]) if (untouched(key) && form[key] === captured[key]) changes[key] = facts[key];
  if (changes.fit && untouched("ease") && JSON.stringify(form.ease) === JSON.stringify(captured.ease)) changes.ease = FIT_EASE[facts.fit];
  return { ...form, ...changes, analysis: facts };
}
function selectChart(id) {
  const c = SIZE_CHARTS.find((c2) => c2.id === id);
  if (!c) throw new Error("\u8BF7\u9009\u62E9\u6709\u6548\u5C3A\u7801\u7CFB\u5217");
  return c;
}
function getSizeRows(form) {
  const c = selectChart(form.chartId);
  if (!Array.isArray(form.sizes) || !form.sizes.length) throw new Error("\u81F3\u5C11\u9009\u62E9\u4E00\u4E2A\u5C3A\u7801");
  const selected = c.rows.filter((r) => form.sizes.includes(r.size));
  if (selected.length !== new Set(form.sizes).size) throw new Error("\u5C3A\u7801\u4E0E\u5F53\u524D\u7CFB\u5217\u4E0D\u4E00\u81F4\uFF0C\u8BF7\u91CD\u65B0\u9009\u62E9");
  return selected;
}
function number(value, label, allowZero = false) {
  if (value === null || value === void 0 || String(value).trim() === "" || !Number.isFinite(Number(value)) || Number(value) < (allowZero ? 0 : Number.MIN_VALUE)) throw new Error(`${label}\u9700\u8981\u586B\u5199${allowZero ? "\u975E\u8D1F" : "\u5927\u4E8E0\u7684"}\u6570\u503C`);
  return Number(value);
}
function buildProduction(form) {
  if (!form.image) throw new Error("\u8BF7\u5148\u4E0A\u4F20\u6B3E\u56FE");
  if (!CATEGORIES[form.category] || !FITS[form.fit] || !SLEEVES[form.sleeve] || !LENGTHS[form.length]) throw new Error("\u8BF7\u9009\u62E9\u6709\u6548\u7684\u6B3E\u5F0F\u3001\u7248\u578B\u3001\u8896\u957F\u548C\u957F\u5EA6");
  const chart = selectChart(form.chartId), sizes = getSizeRows(form);
  const height = number(form.referenceHeight, "\u7248\u578B\u53C2\u8003\u8EAB\u9AD8");
  if (height < 100 || height > 220) throw new Error("\u7248\u578B\u53C2\u8003\u8EAB\u9AD8\u8BF7\u586B\u5199100\u2013220 cm");
  for (const [k, v] of Object.entries(form.ease)) {
    number(v, `${k}\u677E\u91CF`, true);
    if (Number(v) > 100) throw new Error("\u8BF7\u6838\u5BF9\u677E\u91CF\uFF0C\u5355\u9879\u4E0D\u80FD\u8D85\u8FC7100 cm");
  }
  const dimensions = [];
  const add = (key, label, method, origin, fn, bodyKey = null) => dimensions.push({ key, label, method, origin, bodyKey, tolerance: "1", values: Object.fromEntries(sizes.map((r, i) => [r.size, fn(r, i)])) });
  const circumference = (k, label) => add(k, label, "\u6CBF\u5BF9\u5E94\u90E8\u4F4D\u6C34\u5E73\u91CF\u53D6\u4E00\u5468\uFF08\u8868\u5185\u4E3A\u5168\u56F4\uFF0C\u975E\u5E73\u94FA\u534A\u56F4\uFF09", "\u51C0\u4F53\u53C2\u8003 + \u6307\u5B9A\u677E\u91CF", (r) => r[k] === null ? "" : String(round(r[k] + Number(form.ease[k]))), k);
  if (["top", "outer", "dress"].includes(form.category)) circumference("bust", "\u80F8\u56F4");
  if (["dress", "skirt", "trousers"].includes(form.category)) circumference("waist", "\u8170\u56F4");
  if (["dress", "skirt", "trousers"].includes(form.category)) circumference("hip", "\u81C0\u56F4");
  if (["top", "outer", "dress"].includes(form.category)) add("shoulder", "\u80A9\u5BBD", "\u540E\u80A9\u4E24\u80A9\u70B9\u4E4B\u95F4\u5E73\u91CF\uFF1B\u843D\u80A9\u6B3E\u9700\u6309\u7248\u578B\u53E6\u884C\u4FEE\u6B63", "\u8868\u5185\u80A9\u5BBD + \u6307\u5B9A\u589E\u91CF\uFF1B\u7F3A\u5931\u65F6\u5F85\u8865", (r) => r.shoulder === null ? "" : String(round(r.shoulder + Number(form.ease.shoulder))), "shoulder");
  const h = (r) => {
    const m = String(r.height || "").match(/\d+(?:\.\d+)?/g)?.map(Number);
    return m?.length ? m.length > 1 ? (m[0] + m[1]) / 2 : m[0] : height;
  };
  const ratios = { top: { short: 0.28, regular: 0.36, long: 0.44 }, outer: { short: 0.3, regular: 0.4, long: 0.58 }, dress: { short: 0.48, regular: 0.62, long: 0.8 }, skirt: { short: 0.25, regular: 0.39, long: 0.53 }, trousers: { short: 0.26, regular: 0.6, long: 0.65 } };
  add("length", form.category === "trousers" ? "\u88E4\u5916\u957F" : form.category === "skirt" ? "\u88D9\u957F" : "\u8863\u957F", form.category === "trousers" ? "\u4FA7\u8170\u4E0A\u53E3\u81F3\u811A\u53E3\u76F4\u91CF" : form.category === "skirt" ? "\u8170\u4E0A\u53E3\u81F3\u88D9\u6446\u76F4\u91CF" : "\u80A9\u9888\u70B9\u81F3\u4E0B\u6446\u76F4\u91CF", "\u7248\u578B\u6BD4\u4F8B\u9884\u8BBE\u5EFA\u8BAE\uFF08\u975E\u7167\u7247\u5B9E\u6D4B\u3001\u975E\u6807\u51C6\u503C\uFF09", (r) => String(round(h(r) * ratios[form.category][form.length])));
  if (["top", "outer", "dress"].includes(form.category) && form.sleeve !== "none") add("sleeve", "\u8896\u957F", "\u80A9\u70B9\u81F3\u8896\u53E3\uFF1B\u63D2\u80A9\u6216\u843D\u80A9\u6B3E\u9700\u8C03\u6574\u91CF\u6CD5", "\u7248\u578B\u6BD4\u4F8B\u9884\u8BBE\u5EFA\u8BAE\uFF08\u9700\u6253\u6837\u6838\u5BF9\uFF09", (r) => String(round(h(r) * (form.sleeve === "short" ? 0.13 : 0.35))));
  if (form.category === "trousers") {
    add("inseam", "\u5185\u957F", "\u88C6\u5E95\u4EA4\u70B9\u6CBF\u5185\u7F1D\u81F3\u811A\u53E3", "\u7248\u578B\u6BD4\u4F8B\u9884\u8BBE\u5EFA\u8BAE\uFF08\u9700\u6253\u6837\u6838\u5BF9\uFF09", (r) => String(round(h(r) * (form.length === "short" ? 0.095 : form.length === "long" ? 0.48 : 0.43))));
    add("rise", "\u524D\u6D6A", "\u524D\u8170\u4E0A\u53E3\u6CBF\u524D\u88C6\u5F27\u7EBF\u91CF\u81F3\u88C6\u5E95\u4EA4\u70B9", "\u5FC5\u987B\u7531\u7248\u5E08\u6216\u6837\u8863\u8865\u5145\u786E\u8BA4", () => "");
    add("thigh", "\u5927\u817F\u56F4", "\u88C6\u4E0B\u6307\u5B9A\u4F4D\u7F6E\u6C34\u5E73\u4E00\u5468\uFF0C\u9700\u7EA6\u5B9A\u91CF\u53D6\u4F4D\u7F6E", "\u5FC5\u987B\u7531\u7248\u5E08\u6216\u6837\u8863\u8865\u5145\u786E\u8BA4", () => "");
  }
  return { id: makeId("SC"), date: day(), sourceKey: sourceKey(form), source: clone(form), chartLabel: chart.label, chartSource: CHART_SOURCE, sizeRows: clone(sizes), dimensions, status: "\u5C3A\u5BF8\u5EFA\u8BAE / \u5F85\u786E\u8BA4" };
}
function validateProduction(p) {
  if (!p?.dimensions?.length) throw new Error("\u8BF7\u5148\u751F\u6210\u751F\u4EA7\u5355");
  for (const row2 of p.dimensions) {
    for (const s of p.sizeRows) number(row2.values[s.size], `${s.size} ${row2.label}`);
    number(row2.tolerance, `${row2.label}\u5141\u5DEE`, true);
  }
  return true;
}
function orderRows(p, oldRows = []) {
  const colors = [...new Set(String(p.source.colors || "\u672A\u6307\u5B9A\u989C\u8272").split(/[、,，;；\n]/).map((s) => s.trim()).filter(Boolean))];
  return colors.flatMap((color) => p.sizeRows.map((s) => {
    const key = JSON.stringify([color, s.size]);
    const matches = oldRows.filter((x) => x && x.key === key);
    const old = matches.length === 1 && matches[0].color === color && matches[0].size === s.size ? matches[0] : undefined;
    return { key, color, size: s.size, qty: old?.qty ?? "", price: old?.price ?? "" };
  }));
}
function prepareOrderDraft(p, previous = {}) {
  const image = p.source.image;
  const code = String(p.source.code || "").trim();
  let oldContext;
  try { oldContext = JSON.parse(previous.contextKey); } catch { /* Missing or invalid context cannot establish ownership. */ }
  const sameStyle = oldContext && typeof oldContext.image === "string" && typeof oldContext.code === "string"
    && oldContext.image === image && (!oldContext.code.trim() || !code || oldContext.code.trim() === code);
  // Remember a temporarily cleared code, so clearing then replacing it cannot transfer a draft to another style.
  const contextKey = JSON.stringify({ image, code: code || (sameStyle ? oldContext.code.trim() : "") });
  if (!sameStyle) return { contextKey, number: makeId("DD"), supplier: "", deadline: "", notes: "", rows: orderRows(p) };
  return { ...previous, contextKey, rows: orderRows(p, Array.isArray(previous.rows) ? previous.rows : []) };
}
function moneyCents(price) {
  const n = number(price, "\u5355\u4EF7", true);
  if (n > 9999999 || !/^(?:\d+)(?:\.\d{1,2})?$/.test(String(price))) throw new Error("\u5355\u4EF7\u6700\u591A\u4E24\u4F4D\u5C0F\u6570\uFF0C\u4E14\u4E0D\u80FD\u8D85\u8FC79999999\u5143");
  return Math.round(n * 100);
}
function buildOrder(p, confirmedKey, form, draft) {
  if (!p || p.sourceKey !== sourceKey(form)) throw new Error("\u6B3E\u5F0F\u6216\u5C3A\u7801\u5DF2\u53D8\u5316\uFF0C\u8BF7\u91CD\u65B0\u751F\u6210\u751F\u4EA7\u5355");
  validateProduction(p);
  if (productionKey(p) !== confirmedKey) throw new Error("\u8BF7\u5148\u786E\u8BA4\u5F53\u524D\u6210\u8863\u5C3A\u5BF8");
  if (!form.code.trim() || !form.customer.trim()) throw new Error("\u5236\u4F5C\u8BA2\u5355\u524D\u8BF7\u586B\u5199\u6B3E\u53F7\u548C\u5BA2\u6237");
  if (!form.colors.trim()) throw new Error("\u5236\u4F5C\u8BA2\u5355\u524D\u8BF7\u586B\u5199\u5B9E\u9645\u989C\u8272");
  if (!draft.number.trim()) throw new Error("\u8BF7\u586B\u5199\u8BA2\u5355\u7F16\u53F7");
  const validKeys = new Set(orderRows(p).map((r) => r.key));
  const lines = [];
  for (const r of draft.rows) {
    if (!validKeys.has(r.key)) throw new Error("\u8BA2\u5355\u989C\u8272\u5C3A\u7801\u5DF2\u53D8\u5316\uFF0C\u8BF7\u91CD\u65B0\u5E26\u5165");
    if (r.qty === "") continue;
    const n = Number(r.qty);
    if (!Number.isSafeInteger(n) || n < 0 || n > 1e6) throw new Error("\u6570\u91CF\u5FC5\u987B\u662F0\u20131000000\u7684\u6574\u6570");
    if (n === 0) continue;
    const cents = moneyCents(r.price);
    lines.push({ ...r, qty: n, unitCents: cents, amountCents: cents * n });
  }
  if (!lines.length) throw new Error("\u81F3\u5C11\u586B\u5199\u4E00\u9879\u5927\u4E8E0\u7684\u8BA2\u5355\u6570\u91CF");
  const amountCents = lines.reduce((s, r) => s + r.amountCents, 0);
  if (!Number.isSafeInteger(amountCents)) throw new Error("\u8BA2\u5355\u91D1\u989D\u8FC7\u5927");
  return { id: draft.number, date: day(), sourceId: p.id, productionKey: productionKey(p), draftKey: JSON.stringify(draft), source: clone(form), production: { ...clone(p), status: "\u6210\u8863\u5C3A\u5BF8\u5DF2\u4EBA\u5DE5\u786E\u8BA4" }, status: "\u8BA2\u5355\u8349\u7A3F / \u89C4\u683C\u5DF2\u786E\u8BA4", supplier: draft.supplier, deadline: draft.deadline, notes: draft.notes, rows: lines, quantity: lines.reduce((s, r) => s + r.qty, 0), amountCents };
}

export { FIT_EASE, SIZE_CHARTS, CATEGORIES, FITS, SLEEVES, LENGTHS, initialProductionState, mergeGarmentAnalysis, buildProduction, validateProduction, productionKey, sourceKey, prepareOrderDraft, buildOrder };
