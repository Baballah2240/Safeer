import {ticketQr} from './ticket-qr.js';
import {Injectable,OnModuleDestroy,OnModuleInit} from '@nestjs/common';
import {randomBytes,randomUUID} from 'node:crypto';
import type {PoolClient} from 'pg';
import {Database} from './database.js';
import {countries,countryOf,defaultCountry} from './countries.js';
import {paymobCheckout,paymobConfig,paymobVerify} from './paymob.js';
import {myfatoorahCheckout,myfatoorahConfig,myfatoorahStatus} from './myfatoorah.js';
// D144: which card provider serves a country, and whether it is configured on this server.
export const cardReady=(country:unknown)=>country==='EG'?paymobConfig()!==null:myfatoorahConfig(country)!==null;
import {IdentityService} from './identity.service.js';
import {body,digest,text,uuid,version,fail,stopIndex} from './security.js';

const alphabet='23456789ABCDEFGHJKLMNPQRSTUVWXYZ',referencePattern=/^SF-[2-9A-HJ-NP-Z]{8}$/;
const reference=()=>'SF-'+[...randomBytes(8)].map(byte=>alphabet[byte%32]).join('');
export const seatList=(value:unknown)=>seatLabels(value);
const seatLabels=(value:unknown)=>{
 if(!Array.isArray(value)||value.length<1||value.length>10)fail('INVALID_SEATS');
 const labels=value.map(label=>{if(typeof label!=='string'||label.length<1||label.length>8)fail('INVALID_SEATS');return label;});
 if(new Set(labels).size!==labels.length)fail('INVALID_SEATS');return labels;
};
// The passenger's browser creates the key and is the only holder of it. Only its hash is stored, so the reference alone cannot open or release a hold.
const accessHash=(value:unknown)=>digest('safeer-hold-v1:'+uuid(value));
const arabicDigits=(value:string)=>value.replace(/[\u0660-\u0669\u06f0-\u06f9]/g,c=>String(c.charCodeAt(0)%16));
// Local numbers of the company's country (D135; Sudan by default) and Arabic digits are accepted, and
// everything is stored in international form.
export function mobileNumber(value:unknown,code='INVALID_MOBILE',country:unknown=defaultCountry){
 if(typeof value!=='string'||value.length>30)fail(code);
 const place=countryOf(country);
 let digits=arabicDigits(value).replace(/[\s()\-.\u200e\u200f]/g,'');
 if(digits.startsWith('00'))digits='+'+digits.slice(2);
 else if(/^0[0-9]+$/.test(digits)&&place.nsn.includes(digits.length-1))digits='+'+place.calling+digits.slice(1);
 else if(place===countries.SD&&/^[19][0-9]{8}$/.test(digits))digits='+249'+digits;
 // D144: countries whose local numbers have no leading 0 (Kuwait 5xxxxxxx, Qatar 3/5/6/7xxxxxxx) or typed without it.
 else if(place!==countries.SD&&/^[1-9][0-9]+$/.test(digits)&&place.nsn.includes(digits.length))digits='+'+place.calling+digits;
 if(!/^\+[1-9][0-9]{7,14}$/.test(digits)||(digits.startsWith('+249')&&digits.length!==13))fail(code);
 return digits;
}
const fullName=(value:unknown)=>{
 if(typeof value!=='string'||/[\u0000-\u001f\u007f]/.test(value))fail('INVALID_PASSENGERS');
 const name=value.trim().replace(/\s+/g,' ');
 if(name.length<2||name.length>100||!/\p{L}/u.test(name))fail('INVALID_PASSENGERS');return name;
};
// What a traveler says they carry. Nothing is checked until staff register a bag.
const luggageNote=(value:unknown)=>{if(value===undefined||value===null)return null;if(typeof value!=='string'||value.length>1000||/[\u0000-\u001f\u007f]/.test(value))fail('INVALID_PASSENGERS');const note=value.trim();if(note.length>300)fail('INVALID_PASSENGERS');return note||null;};
const optionalMobile=(value:unknown,country:unknown)=>value===undefined||value===null||value===''?null:mobileNumber(value,undefined,country);
// One traveler for each requested seat, no more and no fewer.
export function saleTravelers(value:unknown,labels:string[],country:unknown){
 if(!Array.isArray(value)||value.length!==labels.length)fail('INVALID_PASSENGERS');
 const rows=value.map(row=>{const data=body(row,['seat','name','mobile','luggage']);if(!labels.includes(data.seat as string))fail('INVALID_PASSENGERS');return {seat:data.seat as string,name:fullName(data.name),mobile:optionalMobile(data.mobile,country),luggage:luggageNote(data.luggage)};});
 if(new Set(rows.map(row=>row.seat)).size!==labels.length)fail('INVALID_PASSENGERS');
 return rows.sort((a,b)=>a.seat.localeCompare(b.seat));
}

@Injectable()
export class ReservationService implements OnModuleInit,OnModuleDestroy {
 private timer?:NodeJS.Timeout;
 private eraser?:NodeJS.Timeout;
 private jobs={holds:{state:'starting',lastSuccessAt:null as string|null},retention:{state:'starting',lastSuccessAt:null as string|null}};
 private tasks:Partial<Record<'holds'|'retention',Promise<void>>>={};
 constructor(private readonly db:Database,private readonly identity:IdentityService){}
 // Holds stop counting the moment they expire. This job only tidies the records and releases the rows for reporting.
 onModuleInit(){void this.sweep();this.timer=setInterval(()=>void this.sweep(),30000);this.timer.unref();void this.erase();this.eraser=setInterval(()=>void this.erase(),3600000);this.eraser.unref();}
 async onModuleDestroy(){clearInterval(this.timer);clearInterval(this.eraser);await Promise.all(Object.values(this.tasks));}
 maintenance(){return {holds:{...this.jobs.holds},retention:{...this.jobs.retention}};}
 private job(name:'holds'|'retention',action:()=>Promise<void>){
  if(this.tasks[name])return this.tasks[name]!;
  this.jobs[name].state='running';
  const task=(async()=>{try{await action();this.jobs[name].state='ok';this.jobs[name].lastSuccessAt=new Date().toISOString();}catch{this.jobs[name].state='failed';}finally{delete this.tasks[name];}})();
  this.tasks[name]=task;return task;
 }
 // Retention: names and numbers go 90 days after the trip ends (D31). Runs on start and hourly. Short batches drain a backlog without one long transaction.
 erase(){return this.job('retention',async()=>{
   await this.db.pool.query('SELECT safeer.erase_stale_trip_locations()');
   for(let batch=0;batch<200;batch++){if((await this.db.pool.query('SELECT safeer.erase_due_passenger_data() AS n')).rows[0].n<500)break;}
   await this.db.pool.query('DELETE FROM safeer.auth_throttles WHERE resets_at<=clock_timestamp()');
  });}
 sweep(){return this.job('holds',async()=>{await this.db.pool.query('SELECT safeer.expire_due_holds()');});}
 private one(sql:string,values:unknown[]){return this.db.pool.query(sql,values).then(result=>result.rows[0]?.row??null);}
 private async presentation(code:string,access:string|null,mobile:string|null){
  const row=await this.one('SELECT safeer.passenger_booking($1,$2,$3) AS row',[code,access,mobile]);
  if(!row)fail('NOT_FOUND',404);
  // D136: offer card payment only to the holder (access key), on a held booking, when the company takes cards.
  const card=access!==null&&row.status==='held'&&cardReady(await this.one('SELECT safeer.booking_country($1) AS row',[code]))&&await this.one('SELECT safeer.booking_card($1) AS row',[code])===true;
  const paymentChoice=access===null?null:await this.one('SELECT safeer.public_payment_choice($1,$2) AS row',[code,access]);
  return {...row,paymentChoice,cardPayment:card,tickets:(row.tickets as Array<Record<string,unknown>>).map(({qrToken,...ticket})=>({...ticket,...(typeof qrToken==='string'?{qr:ticketQr(qrToken)}:{})}))};
 }
 // D89: the trip page for one journey (from and to are stop indexes; missing means the whole trip).
 async trip(id:string,from?:unknown,to?:unknown){uuid(id);const row=await this.one('SELECT safeer.public_trip($1,$2::integer,$3::integer) AS row',[id,stopIndex(from),stopIndex(to)]);if(!row)fail('NOT_FOUND',404);const connection=await this.one('SELECT safeer.public_trip_connection($1) AS row',[id]);return connection?{...row,connection,seats:[],seatsLeft:0}:row;}
 // Counts seats, not requests, so one client cannot hold whole buses a few requests at a time.
 private async throttle(client:string,seats:number){if(await this.spend('hold:'+client,seats)>120)fail('RATE_LIMITED',429,'Please wait and try again.');}
 private async spend(name:string,amount:number){
  const key=digest(name);
  return this.db.transaction(async c=>{
   await c.query('DELETE FROM safeer.auth_throttles WHERE key_hash=$1 AND resets_at<=clock_timestamp()',[key]);
   return (await c.query(`INSERT INTO safeer.auth_throttles(key_hash,attempts,resets_at) VALUES($1,$2,clock_timestamp()+interval '15 minutes') ON CONFLICT(key_hash) DO UPDATE SET attempts=safeer.auth_throttles.attempts+$2 RETURNING attempts`,[key,amount])).rows[0].attempts as number;
  },false);
 }
 // Both limits count before the answer is known, so a guess costs the same whether or not the booking exists. Successes give their attempt back.
 private async guarded<T>(reference:string,client:string,action:()=>Promise<T|null>){
  // The client limit comes first, so a client already over it cannot use up another booking's attempts.
  if(await this.spend('lookup:'+client,1)>30||await this.spend('lookup-ref:'+reference,1)>5)fail('RATE_LIMITED',429,'Please wait and try again.');
  const row=await action();if(!row)fail('NOT_FOUND',404);
  const key=digest('lookup-ref:'+reference);await this.db.pool.query('DELETE FROM safeer.auth_throttles WHERE key_hash=$1 AND attempts=1',[key]);await this.db.pool.query('UPDATE safeer.auth_throttles SET attempts=attempts-1 WHERE key_hash=$1 AND attempts>1',[key]);return row;
 }
 private static reference(value:unknown){const code=typeof value==='string'?value.trim().toUpperCase():'';if(!referencePattern.test(code))fail('NOT_FOUND',404);return code;}
 // Holds use the shared service lock so different trips never wait on each other. Each trip is serialized by its own row lock.
 async hold(input:unknown,client:string){
  const data=body(input,['tripId','seats','key','mobile','travelers','fromIndex','toIndex']),tripId=uuid(data.tripId),labels=seatLabels(data.seats),access=accessHash(data.key),country=await this.one('SELECT safeer.trip_country($1) AS row',[tripId]),mobile=mobileNumber(data.mobile,undefined,country),people=saleTravelers(data.travelers,labels,country),from=stopIndex(data.fromIndex),to=stopIndex(data.toIndex);
  // The journey is part of the request, so a retry with other stops is refused instead of returning the first hold.
  const request=digest('safeer-request-v1:'+data.key+JSON.stringify([tripId,[...labels].sort(),mobile,people,...(from===null&&to===null?[]:[[from,to]])]));
  // A retry of a hold that already exists costs nothing, so a lost reply can always be recovered.
  if(!await this.one('SELECT safeer.public_booking_by_key($1) AS row',[access]))await this.throttle(client,labels.length);
  const row=await this.db.transaction(async c=>(await c.query('SELECT safeer.public_book($1,$2,$3,$4,$5,$6,$7,$8,$9::integer,$10::integer) AS row',[tripId,labels,randomUUID(),reference(),access,request,mobile,JSON.stringify(people),from,to])).rows[0].row,false);
  return this.presentation(row.reference,access,null);
 }
 async booking(code:string,key:unknown){
  if(!referencePattern.test(code))fail('NOT_FOUND',404);
  return this.presentation(code,accessHash(key),null);
 }
 async current(key:unknown){const row=await this.one('SELECT safeer.public_booking_by_key($1) AS row',[accessHash(key)]);if(!row)fail('NOT_FOUND',404);return this.presentation(row.reference,accessHash(key),null);}
 async lookup(input:unknown,client:string){
  const data=body(input,['reference','mobile']),code=ReservationService.reference(data.reference),mobile=mobileNumber(data.mobile,'INVALID_INPUT',await this.one('SELECT safeer.booking_country($1) AS row',[code]));
  return this.guarded(code,client,()=>this.presentation(code,null,mobile));
 }
 async paymentChoice(code:string,input:unknown,client:string){
  if(!referencePattern.test(code))fail('NOT_FOUND',404);
  const value=body(input,['key','method','reference','proof','destinationRevision']),access=accessHash(value.key);
  if(await this.spend('bankak-proof:'+client,1)>20)fail('RATE_LIMITED',429);
  let reference:string|null=null, mime:string|null=null, bytes:Buffer|null=null;
  if(value.method==='bank_transfer'){
   reference=text(value.reference,1,100);
   if(typeof value.proof!=='string')fail('PROOF_REQUIRED');
   const match=/^data:(image\/(?:jpeg|png|webp)|application\/pdf);base64,([A-Za-z0-9+/]+={0,2})$/.exec(value.proof as string);
   if(!match)fail('INVALID_PROOF');
   const [,contentType,encoded]=match!;
   bytes=Buffer.from(encoded,'base64');mime=contentType;
   if(!bytes.length||bytes.length>8*1024*1024)fail('PROOF_TOO_LARGE',413);
   const format=mime==='image/jpeg'?bytes.subarray(0,3).equals(Buffer.from([255,216,255]))
    :mime==='image/png'?bytes.subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10]))
    :mime==='image/webp'?bytes.toString('ascii',0,4)==='RIFF'&&bytes.toString('ascii',8,12)==='WEBP'
    :bytes.toString('ascii',0,5)==='%PDF-';
   if(!format)fail('INVALID_PROOF');
  }else if(value.method!=='cash'||value.reference!==undefined||value.proof!==undefined)fail('INVALID_INPUT');
  const revision=value.destinationRevision===undefined?null:version(value.destinationRevision);
  const saved=await this.one('SELECT safeer.public_payment_submit($1,$2,$3,$4,$5,$6,$7) AS row',[code,access,value.method,reference,mime,bytes,revision]);
  if(!saved)fail('NOT_FOUND',404);
  return this.presentation(code,access,null);
 }
 // D136: pay a held booking by card. The passenger proves the booking with its access key, as for release.
 cardAvailable(country:unknown){return cardReady(country);}
 async cardCheckout(code:string,input:unknown,origin=''){
  if(!referencePattern.test(code))fail('NOT_FOUND',404);
  const data=body(input,['key','language']),access=accessHash(data.key),id=randomUUID(),language=data.language==='ar'?'ar':'en';
  const country=await this.one('SELECT safeer.booking_country($1) AS row',[code]);if(!cardReady(country))fail('METHOD_DISABLED');
  const started=await this.db.transaction(async c=>(await c.query('SELECT safeer.card_checkout_start($1,$2,$3) AS row',[code,access,id])).rows[0].row,false);
  if(!started)fail('NOT_FOUND',404);
  let checkout:{order:string,url:string};
  try{
   if(started.provider==='myfatoorah'){const mf=myfatoorahConfig(started.countryCode);if(!mf)throw Error('not configured');
    checkout=await myfatoorahCheckout(mf,{amountMinor:started.amountMinor,currency:started.currency,checkoutId:id,reference:started.reference,returnUrl:`${origin}/api/v1/payments/myfatoorah/return?c=${mf.country}`,language});}
   else{const config=paymobConfig();if(!config)throw Error('not configured');const p=await paymobCheckout(config,{amountMinor:started.amountMinor,currency:started.currency,merchantOrderId:id,reference:started.reference});checkout={order:p.orderId,url:p.url};}
  }
  catch{fail('PAYMENT_PROVIDER_UNAVAILABLE',503,'Card payment is not available right now. Try again or pay at the station.');}
  await this.db.pool.query('SELECT safeer.card_checkout_order($1,$2)',[id,checkout.order]);
  return {url:checkout.url};
 }
 /** Paymob's signed result (server callback body or return redirect query). Null when not genuine or unknown. */
 async cardResult(fields:Record<string,unknown>,hmac:unknown,flat:boolean){
  const config=paymobConfig();if(!config)return null;
  const facts=paymobVerify(config,fields,hmac,flat);if(!facts)return null;
  return this.db.transaction(async c=>(await c.query('SELECT safeer.card_checkout_finish($1,$2,$3,$4,$5) AS row',[facts.order,facts.transaction,facts.success,facts.amount,facts.currency])).rows[0].row,false);
 }
/** D144: MyFatoorah. key is the PaymentId of the return redirect (country from the return URL) or the InvoiceId of a
  * webhook (country from Safeer's own checkout). Only MyFatoorah's own answer, fetched with the private token, counts.
  * An unpaid invoice is left open: the passenger may still pay it on the same page. */
 async myfatoorahResult(key:unknown,kind:'PaymentId'|'InvoiceId',country?:unknown,client?:string){
  if(typeof key!=='string'||!/^[0-9A-Za-z-]{1,64}$/.test(key))return null;
  // A return link asks MyFatoorah with Safeer's token, so one visitor may trigger at most 30 lookups per 15 minutes.
  // Webhooks (MyFatoorah's own servers) are not limited per sender; they only call out for a checkout still pending.
  if(client!==undefined&&await this.spend('myfatoorah:'+client,1)>30)return null;
  let place=country;
  if(kind==='InvoiceId'){const seen=await this.one('SELECT safeer.card_checkout_peek($1) AS row',['mf:'+key]) as {countryCode?:string,provider?:string}|null;if(!seen||seen.provider!=='myfatoorah')return null;if((seen as {status?:string}).status!=='pending')return {status:(seen as {status?:string}).status,reference:(seen as {reference?:string}).reference};place=seen.countryCode;}
  const config=myfatoorahConfig(place);if(!config)return null;
  const facts=await myfatoorahStatus(config,key,kind).catch(()=>null);if(!facts)return null;
  const seen=await this.one('SELECT safeer.card_checkout_peek($1) AS row',[facts.order]) as {reference:string,status:string,provider:string,checkoutId:string,countryCode:string}|null;
  if(!seen||seen.provider!=='myfatoorah'||seen.checkoutId!==facts.checkoutId||seen.countryCode!==config.country)return null;
  if(!facts.paid)return {status:seen.status==='pending'?'failed':seen.status,reference:seen.reference};
  return this.db.transaction(async c=>(await c.query('SELECT safeer.card_checkout_finish($1,$2,$3,$4,$5) AS row',[facts.order,facts.transaction,true,facts.amount,facts.currency])).rows[0].row,false);
 }
 async release(code:string,input:unknown,client:string){
  if(!referencePattern.test(code))fail('NOT_FOUND',404);
  const data=body(input,['key','mobile']);
  if(data.mobile!==undefined){
   if(data.key!==undefined)fail('INVALID_INPUT');const mobile=mobileNumber(data.mobile,'INVALID_INPUT',await this.one('SELECT safeer.booking_country($1) AS row',[code]));
   return this.guarded(code,client,()=>this.db.transaction(async c=>(await c.query('SELECT safeer.public_release_by_mobile($1,$2) AS row',[code,mobile])).rows[0].row,false));
  }
  const access=accessHash(data.key);
  const row=await this.db.transaction(async c=>(await c.query('SELECT safeer.public_release($1,$2) AS row',[code,access])).rows[0].row,false);
  if(!row)fail('NOT_FOUND',404);return row;
 }
 async seats(token:string,cid:string,tid:string){uuid(cid);uuid(tid);return this.staff(token,cid,async(c,actor)=>{
  const row=(await c.query('SELECT safeer.staff_seat_map($1,$2) AS row',[cid,tid])).rows[0].row;if(!row)fail('NOT_FOUND',404);
  await this.audit(c,cid,actor,'booking.seats_viewed',tid);return row;
 });}
 private staff<T>(token:string,cid:string,action:(c:PoolClient,actor:string)=>Promise<T>){return this.db.transaction(async c=>{
  const p=await this.identity.principal(c,token);await c.query("SELECT set_config('safeer.session_token',$1,true)",[token]);
  if(!(await c.query('SELECT 1 FROM safeer.companies WHERE id=$1',[cid])).rowCount)fail('NOT_FOUND',404);
  return action(c,p.id);
 },false);}
 private audit(c:PoolClient,cid:string,actor:string,action:string,target:string){return c.query('INSERT INTO safeer.company_audit(id,company_id,actor_id,action,target_id) VALUES($1,$2,$3,$4,$5)',[randomUUID(),cid,actor,action,target]);}
 // The search box takes a reference, a number or part of a name. The audit records that a search happened, never what was typed.
 async bookings(token:string,cid:string,query:unknown){
  uuid(cid);const q=query===undefined||query===''?null:text(query,2,100);
  const upper=q?.toUpperCase()??'',isReference=referencePattern.test(upper),isNumber=Boolean(q)&&!isReference&&/^[+\s()\-.0-9\u0660-\u0669\u06f0-\u06f9\u200e\u200f]+$/.test(q as string);
  return this.staff(token,cid,async(c,actor)=>{
   const row=(await c.query('SELECT safeer.staff_bookings($1,$2,$3,$4) AS row',[cid,isReference?upper:null,isNumber?mobileNumber(q,'INVALID_INPUT',await this.one('SELECT safeer.company_country($1) AS row',[cid])):null,q&&!isReference&&!isNumber?q:null])).rows[0].row;
   await this.audit(c,cid,actor,q?'booking.searched':'booking.listed',cid);return row;
  });
 }
 async bookingDetail(token:string,cid:string,bid:string){uuid(cid);uuid(bid);return this.staff(token,cid,async(c,actor)=>{
  const row=(await c.query('SELECT safeer.staff_booking($1,$2) AS row',[cid,bid])).rows[0].row;if(!row)fail('NOT_FOUND',404);
  const choice=(await c.query('SELECT method,reference,status,review_required AS "reviewRequired" FROM safeer.staff_payment_choice($1,$2,false)',[cid,bid])).rows[0]??null;
  await this.audit(c,cid,actor,'booking.viewed',bid);return {...row,paymentChoice:choice};
 });}
 async correct(token:string,cid:string,bid:string,input:unknown){
  uuid(cid);uuid(bid);const data=body(input,['mobile','travelers','seats','reason','version','currentPassword']),labels=seatLabels(data.seats),reason=text(data.reason,1,300),expected=version(data.version),country=await this.one('SELECT safeer.company_country($1) AS row',[cid]),mobile=mobileNumber(data.mobile,undefined,country),people=saleTravelers(data.travelers,labels,country);
  await this.identity.reauthenticate(token,data.currentPassword);
  return this.staff(token,cid,async(c,actor)=>{
   if(!(await c.query('SELECT safeer.staff_update_travelers($1,$2,$3,$4,$5,$6,$7) AS ok',[cid,bid,actor,expected,mobile,JSON.stringify(people),reason])).rows[0].ok)fail('NOT_FOUND',404);
   await this.audit(c,cid,actor,'booking.corrected',bid);return {id:bid};
  });
 }
 async staffRelease(token:string,cid:string,tid:string,bid:string,input:unknown){
  uuid(cid);uuid(tid);uuid(bid);const data=body(input,['reason','currentPassword']),reason=text(data.reason,1,300);
  await this.identity.reauthenticate(token,data.currentPassword);
  return this.db.transaction(async c=>{
   const p=await this.identity.principal(c,token);await c.query("SELECT set_config('safeer.session_token',$1,true)",[token]);
   if(!(await c.query('SELECT 1 FROM safeer.companies WHERE id=$1',[cid])).rowCount)fail('NOT_FOUND',404);
   if(!(await c.query('SELECT safeer.staff_release($1,$2,$3,$4,$5) AS ok',[cid,tid,bid,p.id,reason])).rows[0].ok)fail('NOT_FOUND',404);
   await c.query('INSERT INTO safeer.company_audit(id,company_id,actor_id,action,target_id) VALUES($1,$2,$3,$4,$5)',[randomUUID(),cid,p.id,'booking.released',bid]);return {id:bid};
  },false);
 }
}
