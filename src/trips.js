import {moneyFormat,minorFromText,textFromMinor,amountStep} from './money.mjs';
import {intlLocale} from './locales/index.js';
import {bindConnectionFields,connectionFields,connectionFromForm} from './trips/connection-form.js';
// Trip scheduling shares the existing staff dialog/session UI. Seats can be held from Section 08; nothing is sold here.
const statusLabel={draft:'Draft',published:'Published',canceled:'Canceled'};
const money=(trip,language)=>trip.fareMinor?moneyFormat(trip.fareMinor,trip.currency,intlLocale(language)):'—';
const name=(row,language,key='name')=>language==='ar'?row[key+'Ar']:row[key+'En'];
// D90: a span of minutes in hours and minutes.
const duration=(minutes,language)=>{const h=Math.floor(minutes/60),m=minutes%60;return language==='ar'?`${h} س${m?` ${m} د`:''}`:`${h} h${m?` ${m} min`:''}`;};
const clockAfter=(trip,minutes)=>new Intl.DateTimeFormat('en-GB',{dateStyle:'short',timeStyle:'short',timeZone:trip.timezone}).format(new Date(Date.parse(trip.departureAt)+minutes*60000));
export function tripsView(data,{t,e,language}){
 const list=data.tripCatalog,routes=(data.routeCatalog?.items||[]).filter(r=>r.active);
 return `<section class="staff-panel"><header class="staff-section-head"><div><h2>${t('Trips')}</h2><p>${t('Plan a trip, assign a bus and driver, then publish it. Passengers can then hold seats.')}</p></div>${list.canManage&&routes.length?`<button type="button" data-trip-create class="staff-primary">${t('Schedule trips')}</button>`:''}</header>${data.capabilities.superAdministrator?`<p><button type="button" data-location-owner>${t('Set trip location owner')}</button></p>`:''}${list.canManage&&!routes.length?`<p>${t('Create an active route first.')}</p>`:''}<div class="staff-filter-row"><label>${t('Search')}<input type="search" id="staff-search" placeholder="${e(t('Search trips'))}"></label><label>${t('Show trips from')}<input type="date" id="trip-from" value="${e(list.from||'')}"></label></div>${list.more?`<p class="staff-muted" role="status" data-trip-more>${t('Showing the first 200 trips. Choose a later date in Show trips from to see the rest.')}</p>`:''}<div class="staff-grid route-catalog">${list.items.map(trip=>{const a=trip.assignment;return `<article class="staff-record" data-search="${e([trip.routeCode,trip.routeNameEn,trip.routeNameAr,trip.date,a?.busCode||''].join(' '))}"><span class="staff-badge trip-${e(trip.status)}">${t(statusLabel[trip.status])}</span><h3>${e(name(trip,language,'routeName'))}</h3><p><bdi>${e(trip.date)} · ${e(trip.time)}</bdi></p><p>${t('Fare')}: <bdi>${e(money(trip,language))}</bdi></p><p class="trip-times">${t('Expected trip time')}: <bdi>${e(duration(trip.durationMinutes||0,language))}</bdi> · ${t('Seat hold')}: <bdi>${e(duration(trip.effectiveHoldMinutes||0,language))}</bdi></p><p>${a?`${t('Bus')}: <bdi>${e(a.busCode)}</bdi> · ${e(name(a,language,'driverName'))}`:t('No bus or driver yet')}</p><div class="staff-actions"><button type="button" data-trip-view="${trip.id}">${t('View trip')}</button>${data.capabilities.bookingsRead&&trip.status!=='draft'?`<button type="button" data-trip-seats="${trip.id}">${t('Seats and holds')}</button>`:''}${list.canManage&&trip.status==='draft'?`<button type="button" data-trip-edit="${trip.id}">${t('Edit trip')}</button>`:''}${list.canManage&&trip.status!=='canceled'?`<button type="button" data-trip-assign="${trip.id}">${t(a?'Change bus or driver':'Assign bus and driver')}</button>`:''}${list.canManage&&trip.status==='draft'?`<button type="button" data-trip-publish="${trip.id}">${t('Publish')}</button>`:''}${list.canManage&&trip.status!=='canceled'&&(trip.status==='draft'||new Date(trip.arrivalAt)>new Date())?`<button type="button" data-trip-cancel="${trip.id}">${t('Cancel trip')}</button>`:''}</div></article>`;}).join('')||`<p>${t('No upcoming trips.')}</p>`}</div></section>`;
}
export function bindTrips(root,data,ctx){
 const {api,openForm,input,currentPassword,dialog,t,e,language}=ctx,path='companies/'+data.company.id+'/trips',list=data.tripCatalog,find=id=>list.items.find(trip=>trip.id===id),routes=(data.routeCatalog?.items||[]).filter(r=>r.active);
 // D72: the server lists at most 200 trips from this day; a later day reaches the rest.
 root.querySelector('#trip-from')?.addEventListener('change',event=>{const value=event.target.value;if(!value||/^\d{4}-\d{2}-\d{2}$/.test(value))ctx.setTripFrom?.(value);});
 const ownerButton=root.querySelector('[data-location-owner]');
 if(ownerButton)ownerButton.onclick=()=>openForm('Set trip location owner',
  `<p>${t('Only this company owner can see live bus locations.')}</p><label>${t('Company owner')}<select name="memberId" required><option value=""></option><option value="none">${t('Disable trip location sharing')}</option>${data.members.filter(member=>member.active).map(member=>`<option value="${e(member.id)}">${e(member.displayName)} · ${e(member.login)}</option>`).join('')}</select></label>`+currentPassword(),
  form=>api(path+'/location-owner','PUT',{memberId:form.get('memberId')==='none'?null:form.get('memberId'),currentPassword:form.get('currentPassword')}));
 const cityName=stop=>{const city=data.cities.find(c=>c.id===stop.cityId);return city?name(city,language):'';};
 // D90: stop times are entered in hours after departure (quarter hours allowed); the last stop is the expected trip time. The server stores minutes.
 const hours=minutes=>String(Math.round(minutes/15)/4);
 const offsetFields=(stops,values)=>stops.map((stop,i)=>`<label>${e(stop.cityNameEn?name(stop,language,'cityName'):cityName(stop))}${i===stops.length-1?` <small>${t('Expected trip time')}</small>`:''}<span class="trip-hours"><input type="number" name="offset" min="${i?0.25:0}" max="168" step="0.25" inputmode="decimal" dir="ltr" required value="${hours(values[i])}" ${i?'':'readonly'}><span>${t('hours')}</span></span></label>`).join('');
 const offsetsFrom=form=>form.getAll('offset').map(value=>Math.round(Number(value)*60));
 const holdField=value=>`<label>${t('Seat hold before payment')}<select name="holdHours">${[1,2,3].map(h=>`<option value="${h}" ${Number(value)===h?'selected':''}>${h} ${t(h===1?'hour':'hours')}</option>`).join('')}</select><small class="staff-muted">${t('A booked seat waits this long for payment, then goes back on sale. Three hours at most.')}</small></label>`;
 const fareField=value=>`<label>${t('Fare')} (${e(data.company?.currency||data.currency||'SDG')})<input name="fare" type="number" min="0" max="1000000" step="${amountStep(cur)}" required value="${value}"></label>`;
 const cur=data.company?.currency||data.currency||'SDG',toMinor=value=>Number(minorFromText(value,cur,{maxWhole:9}));
 const failure=error=>{dialog.innerHTML=`<p role="alert">${e(t(error.message))}</p><button type="button" data-trip-close>${t('Close')}</button>`;dialog.querySelector('[data-trip-close]').onclick=()=>dialog.close();if(!dialog.open)dialog.showModal();};
 const datesBetween=(from,to,days)=>{const out=[];for(let at=Date.parse(from+'T12:00:00Z'),end=Date.parse((to||from)+'T12:00:00Z');at<=end&&out.length<32;at+=86400000)if(!to||days.includes(new Date(at).getUTCDay()))out.push(new Date(at).toISOString().slice(0,10));return out;};
 root.querySelector('[data-trip-create]')?.addEventListener('click',()=>{
  const today=new Date().toISOString().slice(0,10);
  const routeOptions=routes.map(route=>
   `<option value="${e(route.id)}">${e(name(route,language))} · ${e(route.code)}</option>`).join('');
  const weekdayFormat=new Intl.DateTimeFormat(intlLocale(language),{weekday:'long',timeZone:'UTC'});
  const weekdayOptions=[0,1,2,3,4,5,6].map(day=>
   `<label><input type="checkbox" name="day" value="${day}" checked>${e(weekdayFormat.format(new Date(Date.UTC(2026,10,1+day))))}</label>`).join('');
  const fields=`
   <label>${t('Route')}<select name="routeId" required data-trip-route><option value="">${t('Choose route')}</option>${routeOptions}</select></label>
   ${input('date','First date','date',`min="${today}" value="${today}"`)}
   ${input('time','Departure time','time','value="07:00"')}
   <label>${t('Repeat until (optional)')}<input name="until" type="date" min="${today}"></label>
   <fieldset class="staff-checks"><legend>${t('Repeat on')}</legend>${weekdayOptions}</fieldset>
   <p class="staff-muted">${t('Up to 31 trips at once. All of them save, or none do.')}</p>
   ${fareField('0')}
   ${holdField(2)}
   ${connectionFields(list.items,today,{t,e,input,routeName:trip=>name(trip,language,'routeName')})}
   <fieldset class="trip-offsets" data-trip-offsets>
    <legend>${t('Hours after departure at each stop')}</legend>
    <p class="staff-muted">${t('Choose a route to enter stop times.')}</p>
   </fieldset>
   ${currentPassword()}`;
  openForm('Schedule trips',fields,form=>{
   const dates=datesBetween(form.get('date'),form.get('until'),form.getAll('day').map(Number));
   if(!dates.length||dates.length>31)throw Error('INVALID_TRIP_DATES');
   return api(path,'POST',{
    routeId:form.get('routeId'),
    dates,
    time:form.get('time'),
    offsets:offsetsFrom(form),
    fareMinor:toMinor(form.get('fare')),
    holdHours:Number(form.get('holdHours')),
    ...connectionFromForm(form),
    currentPassword:form.get('currentPassword'),
   });
  });
  bindConnectionFields(dialog);
  const route=dialog.querySelector('[data-trip-route]'),box=dialog.querySelector('[data-trip-offsets]');
  route.onchange=async()=>{if(!route.value)return;try{const detail=await api(`companies/${data.company.id}/routes/${route.value}`);box.innerHTML=`<legend>${t('Hours after departure at each stop')}</legend>`+offsetFields(detail.stops,detail.stops.map((_,i)=>i*60));}catch(error){box.textContent=t(error.message);}};
 });
 const withDetail=async(button,id,action)=>{button.disabled=true;try{const detail=await api(path+'/'+id);if(button.isConnected)action(detail);}catch(error){if(button.isConnected)failure(error);}finally{if(button.isConnected)button.disabled=false;}};
 const showTripDetail=(detail,previous=null)=>{
  const {trip,stops,assignments,connection,location}=detail;
  const locationPanel=location?`<section><h3>${t('Bus location')}</h3>${Number.isFinite(location.latitude)&&Number.isFinite(location.longitude)?`
   <p><bdi>${e(new Intl.DateTimeFormat(intlLocale(language),{dateStyle:'short',timeStyle:'short',timeZone:trip.timezone}).format(new Date(location.observedAt)))}</bdi>
   <a href="https://www.openstreetmap.org/?mlat=${location.latitude}&amp;mlon=${location.longitude}#map=14/${location.latitude}/${location.longitude}" target="_blank" rel="noopener noreferrer">${t('Open map')}</a></p>`:`<p>${t('No recent bus location.')}</p>`}
   <button type="button" data-refresh-location>${t('Refresh location')}</button></section>`:'';

  dialog.innerHTML=`<header class="staff-section-head"><h2>${e(name(trip,language,'routeName'))}</h2><div>${previous?`<button type="button" data-trip-back>${t('Back')}</button>`:''}<button type="button" data-trip-close>${t('Close')}</button></div></header><p><span class="staff-badge trip-${e(trip.status)}">${t(statusLabel[trip.status])}</span></p>${trip.cancelReason?`<p>${t('Reason')}: ${e(trip.cancelReason)}</p>`:''}<ol class="route-stop-list">${stops.map(s=>`<li><strong>${e(name(s,language,'cityName'))}</strong><span>${s.stationNameEn?e(name(s,language,'stationName'))+' · ':''}<bdi>${e(clockAfter(trip,s.offsetMinutes))}</bdi></span></li>`).join('')}</ol>${locationPanel}${connection?`<section><h3>${t('Bus change')}</h3><p><bdi>${e(name(connection,language,'routeName'))}</bdi> · <bdi>${e(connection.departureLocal)}</bdi> · ${t(statusLabel[connection.status])}</p><p>${t('Meeting point')} · <bdi>${e(connection.meetingPoint)}</bdi></p><p>${t('Border crossing')} · <bdi>${e(connection.borderCrossing)}</bdi></p><button type="button" data-view-onward>${t('Onward trip')}</button></section>`:''}<h3>${t('Bus and driver history')}</h3>${assignments.map(a=>`<p class="trip-assignment"><bdi>${e(a.busCode)} · ${e(a.busRegistration)}</bdi> · ${e(name(a,language,'driverName'))} · ${a.seatCount} ${t('seats')}${a.replacedAt?`<br><small>${t('Replaced')}: ${e(a.replacedReason)}</small>`:''}</p>`).join('')||`<p>${t('No bus or driver yet')}</p>`}<p class="staff-muted">${t('Stops and names are saved as they were when this trip was created. Later route edits do not change it.')}</p>`;
  dialog.querySelector('[data-trip-close]').onclick=()=>dialog.close();
  const refreshLocation=dialog.querySelector('[data-refresh-location]');
  if(refreshLocation)refreshLocation.onclick=()=>void withDetail(refreshLocation,trip.id,fresh=>showTripDetail(fresh,previous));
  const onward=dialog.querySelector('[data-view-onward]');
  if(onward)onward.onclick=()=>void withDetail(onward,connection.nextTripId,next=>showTripDetail(next,detail));
  const back=dialog.querySelector('[data-trip-back]');
  if(back)back.onclick=()=>showTripDetail(previous);
  if(!dialog.open)dialog.showModal();else dialog.querySelector('[data-trip-close]').focus();
 };
 root.querySelectorAll('[data-trip-view]').forEach(button=>button.onclick=()=>void withDetail(button,button.dataset.tripView,showTripDetail));
 const holdStatus={held:'Held',expired:'Expired',released:'Released',confirmed:'Paid',refunded:'Refunded'},releasedBy={passenger:'by the passenger',staff:'by staff',trip_canceled:'when the trip was canceled'};
 const when=(trip,value)=>new Intl.DateTimeFormat('en-GB',{dateStyle:'short',timeStyle:'short',timeZone:trip.timezone}).format(new Date(value));
 const showSeats=async(button,trip)=>{
  button.disabled=true;
  try{
   const map=await api(`${path}/${trip.id}/seats`);if(!button.isConnected)return;
   dialog.innerHTML=`<header class="staff-section-head"><h2>${t('Seats and holds')}</h2><button type="button" data-trip-close>${t('Close')}</button></header><p>${e(name(trip,language,'routeName'))} · <bdi>${e(trip.date)} ${e(trip.time)}</bdi></p><div class="trip-seat-map" dir="ltr">${map.seats.map(s=>`<span class="trip-seat ${s.reference?'held':''}" data-seat-row="${s.row}" data-seat-column="${s.column}" title="${e(s.reference||'')}">${e(s.label)}</span>`).join('')}</div><h3>${t('Holds')}</h3>${map.bookingTotal>map.bookings.length?`<p class="staff-muted">${t('Showing live holds and the newest closed ones')}: ${map.bookings.length} / ${map.bookingTotal}</p>`:''}${map.bookings.map(b=>`<article class="trip-assignment"><p><strong><bdi>${e(b.reference)}</bdi></strong> <span class="staff-badge">${t(holdStatus[b.status])}</span></p><p>${t('Seats')}: <bdi>${e(b.seats.join(', '))}</bdi> · <bdi>${e(money({fareMinor:b.amountMinor,currency:b.currency},language))}</bdi></p>${!b.hasDetails?'':b.detailsErased?`<p class="staff-muted">${t('Personal details erased')}</p>`:`<p>${b.travelers.map(p=>`<bdi>${e(p.seat)}</bdi> ${e(p.name)}`).join(' · ')} · <bdi>${e(b.mobile||'')}</bdi></p>`}<p class="staff-muted">${b.status==='held'?`${t('Ends')}: <bdi>${e(when(trip,b.expiresAt))}</bdi>`:`${t('Closed')}: <bdi>${e(when(trip,b.closedAt||b.expiresAt))}</bdi>${b.releasedBy?` · ${t(releasedBy[b.releasedBy])}`:''}${b.releaseReason?` · ${e(b.releaseReason)}`:''}`}</p>${map.canManage&&b.status==='held'?`<button type="button" data-hold-release="${e(b.id)}" data-hold-reference="${e(b.reference)}">${t('Release hold')}</button>`:''}</article>`).join('')||`<p>${t('No holds on this trip yet.')}</p>`}`;
   const grid=dialog.querySelector('.trip-seat-map');grid.style.setProperty('--trip-columns',map.columns);grid.querySelectorAll('.trip-seat').forEach(seat=>{seat.style.gridRow=seat.dataset.seatRow;seat.style.gridColumn=seat.dataset.seatColumn;});
   dialog.querySelector('[data-trip-close]').onclick=()=>dialog.close();
   dialog.querySelectorAll('[data-hold-release]').forEach(item=>item.onclick=()=>openForm('Release hold',`<p><bdi>${e(item.dataset.holdReference)}</bdi></p><p>${t('The seats go back on sale immediately. The passenger will see that the company released them.')}</p>`+input('reason','Reason','text','maxlength="300"')+currentPassword(),f=>api(`${path}/${trip.id}/holds/${item.dataset.holdRelease}/release`,'POST',{reason:f.get('reason'),currentPassword:f.get('currentPassword')})));
   if(!dialog.open)dialog.showModal();
  }catch(error){if(button.isConnected)failure(error);}finally{if(button.isConnected)button.disabled=false;}
 };
 root.querySelectorAll('[data-trip-seats]').forEach(button=>button.onclick=()=>void showSeats(button,find(button.dataset.tripSeats)));
 root.querySelectorAll('[data-trip-edit]').forEach(button=>button.onclick=()=>void withDetail(button,button.dataset.tripEdit,({trip,stops})=>openForm('Edit trip',input('date','Date','date',`value="${e(trip.date)}"`)+input('time','Departure time','time',`value="${e(trip.time)}"`)+fareField(textFromMinor(trip.fareMinor,trip.currency||cur))+holdField(Math.min(3,Math.max(1,Math.round((trip.holdMinutes||trip.effectiveHoldMinutes||60)/60))))+`<fieldset class="trip-offsets"><legend>${t('Hours after departure at each stop')}</legend>${offsetFields(stops,stops.map(s=>s.offsetMinutes))}</fieldset>`+currentPassword(),f=>api(path+'/'+trip.id,'PATCH',{date:f.get('date'),time:f.get('time'),offsets:offsetsFrom(f),fareMinor:toMinor(f.get('fare')),holdHours:Number(f.get('holdHours')),version:trip.version,currentPassword:f.get('currentPassword')}))));
 root.querySelectorAll('[data-trip-assign]').forEach(button=>button.onclick=()=>{
  const trip=find(button.dataset.tripAssign),a=trip.assignment,buses=(data.fleet?.buses||[]).filter(b=>b.active),drivers=(data.driverCatalog?.items||[]).filter(d=>d.active);
  openForm(a?'Change bus or driver':'Assign bus and driver',`<label>${t('Bus')}<select name="busId" required>${buses.map(b=>`<option value="${e(b.id)}" ${b.id===a?.busId?'selected':''}>${e(b.code)} · ${e(b.registration)}</option>`).join('')}</select></label><label>${t('Driver')}<select name="driverId" required>${drivers.map(d=>`<option value="${e(d.id)}" ${d.id===a?.driverId?'selected':''}>${e(name(d,language))} · ${e(d.employeeCode)}</option>`).join('')}</select></label>${a?input('reason','Reason for the change','text','maxlength="300"'):''}`+currentPassword(),f=>api(`${path}/${trip.id}/assignment`,'POST',{busId:f.get('busId'),driverId:f.get('driverId'),reason:f.get('reason')||null,version:trip.version,currentPassword:f.get('currentPassword')}));
 });
 // D79: the same checks the database makes before publishing (migration 0006), shown before the password is asked.
 // The bus and driver rows appear once both are assigned; a catalog this person cannot read is left to the server.
 const readiness=trip=>{const a=trip.assignment,bus=a&&data.fleet?(data.fleet.buses||[]).find(b=>b.id===a.busId):null,driver=a&&data.driverCatalog?(data.driverCatalog.items||[]).find(d=>d.id===a.driverId):null;
  return [['Company approved',data.company.status==='approved',data.capabilities.superAdministrator?'You have full platform access: open Edit company and set Approval status to Approved.':'Only a Super Administrator (the Safeer owner, with full platform access) can approve a company. Ask them to approve it.'],
   ['Bus and driver assigned',Boolean(a),'Use Assign bus and driver on this trip.'],
   ...(a?[['Bus is active',!data.fleet||Boolean(bus?.active),'Turn the bus on in Vehicles, or assign another bus.'],
    ['Driver is active',!data.driverCatalog||Boolean(driver?.active),'Turn the driver on in Drivers, or assign another driver.']]:[]),
   ['Fare set',trip.fareMinor>0,'Set a fare with Edit trip.'],
   ['Departure in the future',Date.parse(trip.departureAt)>Date.now(),'Choose a later date or time with Edit trip.']];};
 const tick=ok=>`<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="${ok?'m5 12 4 4L19 6':'M7 7l10 10M17 7 7 17'}"/></svg>`;
 root.querySelectorAll('[data-trip-publish]').forEach(button=>button.onclick=()=>{const trip=find(button.dataset.tripPublish),checks=readiness(trip),ready=checks.every(([,ok])=>ok);
  openForm('Publish trip',`<p>${e(name(trip,language,'routeName'))} · <bdi>${e(trip.date)} ${e(trip.time)}</bdi></p><ul class="trip-readiness" aria-label="${t('Before publishing')}">${checks.map(([label,ok,fix])=>`<li class="${ok?'is-done':'is-missing'}">${tick(ok)}<span><strong>${t(label)}</strong><span class="staff-visually-hidden"> · ${t(ok?'Done':'Missing')}</span>${ok?'':`<small>${t(fix)}</small>`}</span></li>`).join('')}</ul>`
   +(ready?`<p>${t('A published trip keeps its time and fare. To change them, cancel it and schedule a new one.')}</p>`+currentPassword():`<p class="trip-readiness-note" role="status">${t('Finish the missing items, then publish.')}</p>`),
   f=>api(`${path}/${trip.id}/publish`,'POST',{version:trip.version,currentPassword:f.get('currentPassword')}),{submit:'Publish trip',disabled:!ready});});
 root.querySelectorAll('[data-trip-cancel]').forEach(button=>button.onclick=()=>{const trip=find(button.dataset.tripCancel);openForm('Cancel trip',`<p>${e(name(trip,language,'routeName'))} · <bdi>${e(trip.date)} ${e(trip.time)}</bdi></p><p>${t('This cannot be undone. The bus and driver become free for other trips.')}</p>`+input('reason','Reason','text','maxlength="300"')+currentPassword(),f=>api(`${path}/${trip.id}/cancel`,'POST',{reason:f.get('reason'),version:trip.version,currentPassword:f.get('currentPassword')}));});
}
