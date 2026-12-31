import {test} from 'node:test';
import assert from 'node:assert/strict';
import {normalizeIPAURL, installURL, selectLatestRelease} from '../docs/sign.mjs';
const valid = 'https://github.com/ShamusCheng/SlidePort/releases/download/shamus-sign-111-1/Shamus.ipa';
test('SideInstaller link encodes the whole URL, including a query', () => {
  const url = valid + '?x=1&y=2';
  assert.equal(installURL(url), 'sideinstaller://install?url=' + encodeURIComponent(url));
});
test('only HTTPS IPA links without userinfo or fragments', () => {
  for (const url of ['javascript:alert(1)','http://example.org/app.ipa','https://a:b@example.org/app.ipa','https://example.org/index.html',valid+'#a']) {
    assert.throws(() => normalizeIPAURL(url));
  }
  assert.equal(normalizeIPAURL(' '+valid+' '),valid);
});
function release(id,date,overrides={}) {
  return {tag_name:'shamus-sign-'+id+'-1',published_at:date,draft:false,
    assets:[{name:'Shamus.ipa',state:'uploaded',size:123,
      browser_download_url:'https://github.com/ShamusCheng/SlidePort/releases/download/shamus-sign-'+id+'-1/Shamus.ipa'}],
    ...overrides};
}
test('select newest trusted and uploaded release, ignoring draft and other repos', () => {
  const a=release('111','2026-12-29T09:00:00Z');
  const b=release('222','2026-12-30T09:00:00Z');
  const draft=release('333','2026-12-31T09:00:00Z',{draft:true});
  const fake=release('444','2026-12-31T09:00:00Z',{assets:[{name:'Shamus.ipa',state:'uploaded',size:1,browser_download_url:'https://evil.org/Shamus.ipa'}]});
  assert.equal(selectLatestRelease([fake,a,draft,b]).tag,b.tag_name);
  assert.equal(selectLatestRelease([fake,draft]),null);
  assert.equal(selectLatestRelease({message:'rate limit'}),null);
});
