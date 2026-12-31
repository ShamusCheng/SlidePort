import {API_URL, selectLatestRelease, installURL, normalizeIPAURL} from './sign.mjs';
const byId = id => document.getElementById(id);

function setRelease(release) {
  byId('release-status').textContent = '可供安裝';
  byId('release-detail').textContent = new Intl.DateTimeFormat('zh-TW', {
    year:'numeric', month:'2-digit', day:'2-digit', timeZone:'Asia/Taipei'
  }).format(new Date(release.date)) + ' · ' + (release.size / 1048576).toFixed(1) + ' MB';
  byId('dot').classList.add('ready');
  const a = byId('install'), d = byId('download');
  a.href = installURL(release.url); d.href = release.url;
  a.removeAttribute('aria-disabled'); d.removeAttribute('aria-disabled');
}

async function getRelease() {
  try {
    const r = await fetch(API_URL, {credentials:'omit', cache:'no-store',
      headers:{Accept:'application/vnd.github+json'}});
    if (!r.ok) throw new Error('GitHub HTTP ' + r.status);
    const found = selectLatestRelease(await r.json());
    if (!found) {
      byId('release-status').textContent = '尚未發佈 Shamus IPA';
      byId('release-detail').textContent = '請先在 GitHub Actions 執行發佈工作。';
      return;
    }
    setRelease(found);
  } catch (error) {
    byId('release-status').textContent = '無法取得版本資訊';
    byId('release-detail').textContent = '請稍後再試，或手動貼上公開 IPA 網址。';
    byId('release-error').textContent = '若 GitHub 暫時限制請求，請從底部的版本紀錄開啟 Release。';
    byId('release-error').hidden = false;
  }
}
byId('custom-form').addEventListener('submit', event => {
  event.preventDefault();
  const msg = byId('custom-error');
  msg.hidden = true;
  try {
    const url = normalizeIPAURL(byId('ipa-url').value);
    window.location.href = installURL(url);
  } catch {
    msg.textContent = '請輸入可公開下載的 HTTPS .ipa 網址，不可含帳密或網頁錨點。';
    msg.hidden = false;
  }
});
getRelease();
