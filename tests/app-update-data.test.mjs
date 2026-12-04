import {test} from 'node:test';import assert from 'node:assert/strict';import {validateAppRelease} from '../src/app-update-data.js';import {appRelease} from '../src/app-release.js';
test('release metadata retains independent app versions and accepts only exact published Safeer links',()=>{
 const current=validateAppRelease(appRelease);
 assert.deepEqual(current.apps,appRelease.apps);
 assert.equal(current.versionCode,current.apps.booking.versionCode);
 const next=structuredClone(appRelease),driver=next.apps.driver;
 const [major,minor,patch]=driver.versionName.split('.').map(Number);
 driver.versionName=[major,minor,patch+1].join('.');
 driver.versionCode++;
 driver.tag='v'+driver.versionName;
 const prefix='https://github.com/Baballah2240/Safeer/releases/';
 driver.releasePage=prefix+'tag/'+driver.tag;
 driver.url=prefix+'download/'+driver.tag+'/Safeer-Driver-'+driver.versionName+'.apk';
 const independent=validateAppRelease(next,current);
 assert.equal(independent.apps.driver.versionCode,current.apps.driver.versionCode+1);
 assert.equal(independent.versionCode,current.versionCode);
 for(const mutate of [v=>v.apps.driver.url='https://example.invalid/other.apk',v=>v.apps.driver.versionName='<img>',v=>v.apps.driver.bytes=-1,v=>v.apps.driver.sha256='bad',v=>v.apps.driver.tag='v0.17.0']){const next=structuredClone(appRelease);mutate(next);assert.throws(()=>validateAppRelease(next,current));}
 assert.throws(()=>validateAppRelease({...appRelease,apps:{...appRelease.apps,driver:{...appRelease.apps.driver,versionCode:17999}}},current));
});
