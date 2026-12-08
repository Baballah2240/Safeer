import test from 'node:test';
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {identityFixture} from './support/identity-db.mjs';
import {ok,setup} from './support/boarding-fixture.mjs';

const future=days=>new Date(Date.now()+days*86400000).toISOString().slice(0,10);

test('domestic and Sudan to Egypt departures sell and settle independently under concurrent bookings',()=>identityFixture(async f=>{
 const s=await setup(f,'corridor-load');
 const {id, ...profile}=ok(await f.admin.request(s.base),200).company;
 ok(await f.admin.request(s.base,'PATCH',{...profile,operatingCountries:['EG'],...s.pw}),200);
 const proofCity={code:'CLOSED_CITY',nameEn:'Fictional City',nameAr:'Fictional City',countryCode:'EG',active:true,...s.pw};
 assert.equal((await f.admin.request('cities','POST',proofCity)).error.code,'COUNTRY_CLOSED');
 assert.equal((await f.client().request('platform/countries/EG','PUT',{cityCreationOpen:true,notes:'',version:1,...s.pw})).status,401);
 ok(await f.admin.request('platform/countries/EG','PUT',{cityCreationOpen:true,notes:'',version:1,...s.pw}),200);
 const egypt=ok(await f.admin.request('cities','POST',{
  code:'CORRIDOR_EG',nameEn:'Egypt test destination',nameAr:'Egypt test destination',countryCode:'EG',active:true,...s.pw,
 })).id;
 ok(await f.admin.request('platform/countries/EG','PUT',{cityCreationOpen:false,notes:'Closed for new catalog entries',version:2,...s.pw}),200);
 assert.equal((await f.admin.request('cities','POST',proofCity)).error.code,'COUNTRY_CLOSED');
 assert.equal((await f.admin.request('platform/countries/EG','PUT',{cityCreationOpen:true,notes:'',version:2,...s.pw})).error.code,'STALE_VERSION');
 const internationalRoute=ok(await f.admin.request(s.base+'/routes','POST',{
  code:'CROSS',nameEn:'Sudan to Egypt test',nameAr:'Sudan to Egypt test',active:true,
  stops:[{cityId:s.cities[0]},{cityId:egypt}],...s.pw,
 })).id;

 const departures=[];
 for(const corridor of ['domestic','international']){
  const dates=Array.from({length:4},(_,i)=>future(10+i*2+(corridor==='international'?1:0)));
  const ids=await s.schedule(dates,corridor==='international'?{routeId:internationalRoute,offsets:[0,720]}:{});
  const to=corridor==='international'?'CORRIDOR_EG':'CORRIDOR_LOAD_BB';
  for(const [i,tripId] of ids.entries()){
   await s.publish(tripId);
   const list=ok(await f.client().request(`public/trips?from=CORRIDOR_LOAD_AA&to=${to}&date=${dates[i]}`),200);
   assert.deepEqual(list.items.map(trip=>trip.id),[tripId]);
   departures.push({tripId,corridor});
  }
 }

 const labels=Array.from({length:12},(_,i)=>String(i+1));
 const jobs=departures.flatMap(({tripId,corridor},index)=>[...labels,...labels.slice(0,6)].map((seat,i)=>({
  tripId,seat,clientIp:'10.24.1.'+(index*18+i+1),mobile:corridor==='international'&&i%2===0?'+201012345678':'0912345678',key:randomUUID(),
  travelers:[{seat,name:'Test Traveler '+(index*18+i)}],
 })));
 const submit=({seat,clientIp,...job})=>f.client().request('public/holds','POST',{...job,seats:[seat]},{'x-safeer-client':clientIp});
 const start=performance.now(),results=await Promise.all(jobs.map(submit));
 const elapsed=Math.round(performance.now()-start);
 const winners=jobs.flatMap((job,i)=>results[i].status===201?[{job,reference:results[i].data.reference}]:[]);
 assert.equal(winners.length,96,JSON.stringify(results.reduce((counts,r)=>{
  const label=r.error?.code||r.status;counts[label]=(counts[label]||0)+1;return counts;
 },{})));
 assert.equal(new Set(winners.map(x=>x.job.tripId+'/'+x.job.seat)).size,96);
 assert.equal(new Set(winners.map(x=>x.reference)).size,96);
 for(const r of results.filter(r=>r.status!==201)){assert.equal(r.status,409,r.raw);assert.equal(r.error.code,'SEATS_UNAVAILABLE',r.raw);}

 for(const {tripId} of departures){
  const booking=winners.find(w=>w.job.tripId===tripId);
  const duplicate=ok(await submit(booking.job));
  assert.equal(duplicate.reference,booking.reference);
  const id=(await f.migration.query('SELECT id FROM safeer.bookings WHERE reference=$1',[booking.reference])).rows[0].id;
  const key=randomUUID(),payment={method:'cash',key};
  const pay=()=>f.admin.request(`${s.base}/bookings/${id}/pay`,'POST',payment);
  for(const result of await Promise.all([pay(),pay()]))ok(result);
  const confirmed=ok(await f.admin.request(`${s.base}/bookings/${id}`),200);
  assert.equal(confirmed.tickets.length,1);
  const printed=ok(await f.admin.request(`${s.base}/bookings/${id}/print`,'POST',{document:'tickets'}));
  assert.equal(printed.codes.length,1);
 }
 const payments=await f.migration.query('SELECT count(*)::int AS count FROM safeer.payments WHERE company_id=$1',[s.cid]);
 assert.equal(payments.rows[0].count,8);
 console.log(`Corridor workload: ${departures.length} departures, ${jobs.length} concurrent requests in ${elapsed} ms, 96 unique bookings, 48 conflicts, 8 cash settlements and ticket prints.`);
}));
