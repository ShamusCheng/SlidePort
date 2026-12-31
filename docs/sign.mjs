export const REPO = 'ShamusCheng/SlidePort';
export const API_URL = 'https://api.github.com/repos/' + REPO + '/releases?per_page=100';
export const ASSET_NAME = 'Shamus.ipa';

export function normalizeIPAURL(input) {
  const u = new URL(String(input).trim());
  if (u.protocol !== 'https:' || u.username || u.password || u.hash ||
      !u.pathname.toLowerCase().endsWith('.ipa')) {
    throw new Error('請輸入公開的 HTTPS .ipa 連結，不可含帳密或網頁錨點。');
  }
  return u.href;
}

export function installURL(input) {
  return 'sideinstaller://install?url=' + encodeURIComponent(normalizeIPAURL(input));
}

export function selectLatestRelease(releases) {
  if (!Array.isArray(releases)) return null;
  return releases
    .filter(r => !r.draft && /^shamus-sign-\d+-\d+$/.test(r.tag_name || '') &&
      typeof r.published_at === 'string' && Number.isFinite(Date.parse(r.published_at)))
    .sort((a,b) => Date.parse(b.published_at) - Date.parse(a.published_at))
    .flatMap(r => {
      const expected = 'https://github.com/' + REPO + '/releases/download/' + r.tag_name + '/' + ASSET_NAME;
      const a = Array.isArray(r.assets) && r.assets.find(a => a.name === ASSET_NAME &&
        a.state === 'uploaded' && a.browser_download_url === expected &&
        Number.isSafeInteger(a.size) && a.size > 0);
      return a ? [{tag:r.tag_name, date:r.published_at, url:expected, size:a.size}] : [];
    })[0] || null;
}
