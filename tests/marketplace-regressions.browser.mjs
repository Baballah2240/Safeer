import assert from 'node:assert/strict';
import {mkdtempSync} from 'node:fs';import {tmpdir} from 'node:os';import {join} from 'node:path';
import {chrome} from './support/chrome.mjs';import {startServer} from '../server.mjs';
const web=await startServer({port:0,built:process.env.SAFEER_BROWSER_BUILT==='1'});let browser;
try{
 browser=await chrome(mkdtempSync(join(tmpdir(),'safeer-gap-probes-')));const {send,evaluate,until}=browser;await send('Page.enable');
 await send('Page.addScriptToEvaluateOnNewDocument',{source:`
 window.__requests={};const nativeFetch=fetch.bind(window);const reply=data=>new Response(JSON.stringify({data}),{headers:{'content-type':'application/json'}});
 const row=label=>({id:'00000000-0000-4000-8000-000000000001',companySlug:'fictional',companyNameEn:label,companyNameAr:label,fromNameEn:'A',fromNameAr:'A',toNameEn:'B',toNameAr:'B',date:'2026-11-12',time:'10:00',arrivalTime:'12:00',arrivalDate:'2026-11-12',durationMinutes:120,fareMinor:10000,currency:'SDG',seatsLeft:3,stops:[],busTypeEn:'Fictional bus',busTypeAr:'Fictional bus'});
 window.fetch=async(input,options)=>{const url=new URL(input,location.href);if(!url.pathname.startsWith('/api/v1/public/'))return nativeFetch(input,options);
 if(url.pathname.endsWith('/notice'))return reply({enabled:false});
 if(url.pathname.endsWith('/cities'))return reply({items:[{code:'A',nameEn:'A',nameAr:'A'},{code:'B',nameEn:'B',nameAr:'B'}]});
 if(url.pathname.endsWith('/companies'))return reply({items:[]});
 if(url.pathname.endsWith('/trips')){const from=url.searchParams.get('from');if(!from)return reply({items:[]});await new Promise(resolve=>window.__requests[from]=resolve);return reply({items:[row(from==='A'?'OLD RESULT':'NEW RESULT')]});}
 return reply({});};
 `});
 await send('Page.navigate',{url:web.origin+'/marketplace'});await until('Boolean(document.querySelector("#market-from option[value=A]"))');
 await evaluate(`document.querySelector('#market-from').value='A';document.querySelector('#market-search').requestSubmit()`);await until('Boolean(window.__requests.A)');
 await evaluate(`document.querySelector('#market-from').value='B';document.querySelector('#market-search').requestSubmit()`);await until('Boolean(window.__requests.B)');
 await evaluate('window.__requests.B()');await until('document.body.textContent.includes("NEW RESULT")');
 await evaluate('window.__requests.A()');await evaluate('new Promise(resolve=>setTimeout(resolve,100))');
 const stale=await evaluate(`({filter:new URL(location.href).searchParams.get('from'),hasOld:document.body.textContent.includes('OLD RESULT'),hasNew:document.body.textContent.includes('NEW RESULT')})`);
 assert.equal(stale.filter,'B');assert.equal(stale.hasOld,false);assert.equal(stale.hasNew,true);
 await send('Page.navigate',{url:web.origin+'/marketplace'});await until('Boolean(document.querySelector("#market-from option[value=A]"))');
 await evaluate(`document.querySelector('#market-from').value='A';document.querySelector('#market-from').dispatchEvent(new Event('change',{bubbles:true}));document.querySelector('#market-date').value='2026-11-12';document.querySelector('#market-date').dispatchEvent(new Event('input',{bubbles:true}));document.querySelector('#market-menu-toggle').click()`);
 const languageSelector=await evaluate(`[...document.querySelectorAll('button')].find(b=>b.id.includes('language'))?.id||''`);
 await evaluate(`document.querySelector('#'+${JSON.stringify(languageSelector)}).click()`);
 const draft=await evaluate(`({from:document.querySelector('#market-from').value,date:document.querySelector('#market-date').value})`);
 assert.equal(draft.from,'A');assert.equal(draft.date,'2026-11-12');
 await send('Page.addScriptToEvaluateOnNewDocument',{source:`
 const previousFetch=fetch.bind(window);
 const connectedId='00000000-0000-4000-8000-000000000002';
 const connection={fromNameEn:'Khartoum',fromNameAr:'Khartoum',toNameEn:'Aswan',toNameAr:'Aswan',transferNameEn:'Transfer',transferNameAr:'Transfer',fromCountry:'SD',toCountry:'EG',departureAt:'2027-01-01T05:00:00Z',handoverAt:'2027-01-01T08:00:00Z',arrivalAt:'2027-01-01T11:00:00Z',originTimezone:'Africa/Khartoum',destinationTimezone:'Africa/Cairo',firstBus:'BASE-BUS',nextBus:'ONWARD-BUS',ready:true,meetingPoint:'Terminal A',borderCrossing:'Argeen'};
 const connected={id:connectedId,companySlug:'fictional',date:'2027-01-01',connection,seats:[]};
 const packet=data=>new Response(JSON.stringify({data}),{headers:{'content-type':'application/json'}});
 const oldInterval=setInterval.bind(window);
 window.setInterval=(fn,ms,...args)=>oldInterval(fn,ms===15000?80:ms,...args);
 window.fetch=(input,options)=>{
  const {pathname,searchParams}=new URL(input,location.href);
  if(pathname.endsWith('/trips')&&searchParams.get('to')==='EG')return Promise.resolve(packet({items:[connected]}));
  if(pathname.endsWith('/cities'))return Promise.resolve(packet({items:[{code:'SD',nameEn:'Khartoum',nameAr:'Khartoum'},{code:'EG',nameEn:'Aswan',nameAr:'Aswan'}]}));
  if(pathname.endsWith('/trips/'+connectedId))return Promise.resolve(packet({...connected,connection:{...connection,nextBus:window.__newBus||connection.nextBus}}));
  if(pathname.endsWith('/companies/fictional'))return Promise.resolve(packet({company:{nameEn:'Fictional',nameAr:'Fictional',tripCount:1},trips:[connected]}));
  return previousFetch(input,options);
 };
 `});
 const filtered='/marketplace?from=SD&to=EG&date=2027-01-01&passengers=2&lang=ar';
 await send('Emulation.setDeviceMetricsOverride',{width:320,height:720,deviceScaleFactor:1,mobile:false});
 await send('Page.navigate',{url:web.origin+filtered});
 await until('Boolean(document.querySelector(".market-trip .market-book"))');
 await evaluate('document.querySelector(".market-trip .market-book").click()');
 await until('Boolean(document.querySelector(".market-connection"))');
 assert.equal(await evaluate('document.documentElement.dir'),'rtl');
 assert.equal(await evaluate('Boolean(document.querySelector("#market-seats"))'),false);
 assert.ok(await evaluate('document.documentElement.scrollWidth<=innerWidth+2'));
 await evaluate('document.querySelector("#market-connection-back").focus();window.__newBus="REPLACEMENT-BUS"');
 await until('document.querySelector(".market-connection").textContent.includes("REPLACEMENT-BUS")');
 assert.equal(await evaluate('document.activeElement.id'),'market-connection-back');
 await evaluate('document.querySelector(".market-connection nav a").click()');
 await until('Boolean(document.querySelector("#market-from"))');
 assert.equal(await evaluate('location.pathname+location.search'),filtered);
 await send('Page.navigate',{url:web.origin+'/company/fictional'});
 await until('Boolean(document.querySelector(".market-trip .market-book"))');
 await evaluate('document.querySelector(".market-trip .market-book").click()');
 await until('Boolean(document.querySelector(".market-connection"))');
 assert.equal(await evaluate('document.querySelector(".market-connection nav a").getAttribute("href")'),'/company/fictional');
 console.log('Marketplace regressions passed: latest search, bilingual drafts, itinerary refresh, and return links.');
}finally{await browser?.close();await web.close();}
