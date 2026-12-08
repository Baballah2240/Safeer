import {transferView,bindTransfer} from './transfers.js';
import {intlLocale} from './locales/index.js';
import {financeView,bindFinance,resetFinance} from './finance.js';
import {countries,countryName,countryOptions,bindCountryDefaults} from './countries.js';
bindCountryDefaults();
import {routesView,bindRoutes} from './routes.js';
import {fleetView,bindFleet,driversView,bindDrivers} from './fleet.js';
import {tripsView,bindTrips} from './trips.js';
import {publicPageView,bindPublicPage} from './public-page.js';
import {bookingsView,bindBookings,openBookingNext} from './bookings.js';
import {luggageView,bindLuggage,resetLuggage} from './luggage.js';
import {shipmentsView,bindShipments,resetShipments} from './shipments.js';
import {operationsView,bindOperations,resetOperations} from './operations.js';
import {stationView,bindStation,resetStation} from './station.js';
import {billingView,bindBilling,brandingView,bindBranding,applyBrand,companyLogoUrl} from './billing.js';
export const companyState={id:'',section:'operations',tripFrom:''};
export function resetCompanies(){resetFinance();companyState.id='';companyState.section='operations';companyState.tripFrom='';openBookingNext(null);resetLuggage();resetShipments();resetOperations();resetStation();}
export async function loadCompanies(api){
  const list=await api('companies');
  if(companyState.id&&!list.items.some(c=>c.id===companyState.id))resetCompanies();
  if(!companyState.id&&list.items.length===1&&!list.canCreate)companyState.id=list.items[0].id;
  if(!companyState.id)return list;
  const base='companies/'+companyState.id;
  const [workspace,transfer]=await Promise.all([api(base),api(base+'/transfer-settings')]);
  workspace.transfer=transfer;
  workspace.capabilities.transfers=Boolean(transfer.settings||transfer.reviewer);
  // D92: settle the section before the menu is drawn; station staff (no trip access) start on Sessions.
  const cap=workspace.capabilities,sections=companySections(cap);
  if(!sections.some(([id])=>id===companyState.section))companyState.section=cap.stationScreen&&!cap.operations?'sessions':sections[0][0];
  return {...workspace,selectionCount:list.items.length,canCreate:list.canCreate};
}

const sectionLoads=new WeakMap();
function sectionResources(data,section){
  const cap=data.capabilities;
  const route=['routeCatalog','routes'],fleet=['fleet','fleet'],drivers=['driverCatalog','drivers'];
  const tripQuery=companyState.tripFrom?'?from='+encodeURIComponent(companyState.tripFrom):'';
  return ({
    routes:[route],fleet:[fleet],drivers:[drivers],
    trips:[['tripCatalog','trips'+tripQuery],...(cap.routesRead?[route]:[]),...(cap.fleetRead?[fleet]:[]),...(cap.driversRead?[drivers]:[])],
    public:[['publicProfile','public-profile']],billing:[['billing','billing']],
  })[section]?.filter(([key])=>!Object.hasOwn(data,key))||[];
}

export function companyView(data,{t,e,language}){
  const name=r=>e(language==='ar'?r.nameAr:r.nameEn);
  const badge=label=>`<span class="staff-badge">${e(t(label))}</span>`;
  const button=(attr,label)=>`<button type="button" ${attr}>${t(label)}</button>`;
  if(!data.company)return `<section class="staff-panel"><header class="staff-section-head"><div><h1>${t('Companies')}</h1><p>${t('Only companies you are authorized to access appear here.')}</p></div>${data.canCreate?button('data-company-create class="staff-primary"','Create company'):''}</header><div class="staff-grid">${data.items.map(c=>`<article class="staff-record"><strong>${name(c)}</strong><p><bdi>${e(c.slug)}</bdi></p>${badge(c.status)}<div class="staff-actions">${button(`data-company-open="${c.id}"`,'Open company')}</div></article>`).join('')||`<p>${t('No company access assigned.')}</p>`}</div></section>`;
  const c=data.company,cap=data.capabilities;
  const when=value=>new Intl.DateTimeFormat(intlLocale(language),{dateStyle:'medium',timeStyle:'short',timeZone:c.timezone}).format(new Date(value));
  const sections=companySections(cap);
  if(!sections.some(([id])=>id===companyState.section))companyState.section=cap.stationScreen&&!cap.operations?'sessions':sections[0][0];
  // D81: until a Super Administrator approves the company its trips cannot be published or booked; say so on every page.
  const approvalTitle={pending:'This company is waiting for approval. Its trips cannot be published until it is approved.',suspended:'This company is suspended. Its trips cannot be published or booked.',archived:'This company is archived. Its trips cannot be published or booked.'}[c.status];
  const approval=approvalTitle?`<aside class="staff-alert company-approval" role="note"><span class="company-approval-copy"><strong>${t(approvalTitle)}</strong><span>${t(cap.superAdministrator?'You have full platform access: open Edit company and set Approval status to Approved.':'Only a Super Administrator (the Safeer owner, with full platform access) can approve a company. Ask them to approve it.')}</span></span>${cap.superAdministrator&&cap.profile?button('data-company-edit class="staff-primary"','Edit company'):''}</aside>`:'';
  const settingsSections=companySections(cap).filter(r=>r[3]==='settings'),settingsButton=settingsSections.length&&!settingsSections.some(r=>r[0]===companyState.section)?`<button type="button" class="secondary company-settings-button" data-company-settings>${sideIcon('gear')}<span>${t('Settings')}</span></button>`:'';
  const countryButton=cap.superAdministrator?`<button type="button" data-company-country="${e(c.countryCode)}">${t('View country')}</button>`:'';
  const title=`<header class="staff-welcome company-head"><div><p class="staff-eyebrow">${t('Company workspace')}</p><h1>${name(c)}</h1>${cap.superAdministrator?'':`<p>${t('Your access is limited to your assigned company and resources.')}</p>`}</div><div class="staff-actions">${badge(c.status)}${countryButton}${settingsButton}${data.selectionCount>1||data.canCreate?button('data-company-back','All companies'):''}</div></header>`+approval;
  if(sectionResources(data,companyState.section).length){
    const failed=sectionLoads.get(data)?.get(companyState.section)?.failed;
    return title+(failed?`<p class="staff-alert bad" role="alert">${t('REQUEST_FAILED')}</p><button type="button" data-company-section-retry>${t('Refresh')}</button>`:
      `<p class="staff-loading" role="status">${t('Loading…')}</p>`);
  }
  const branch=id=>data.branches.find(b=>b.id===id),station=id=>data.stations.find(s=>s.id===id);
  const assignment=a=>`${e(t(data.roles.find(r=>r.id===a.roleId)?.displayName||'Company roles'))}${a.branchId?' · '+(branch(a.branchId)?name(branch(a.branchId)):t('branch')):''}${a.stationId?' / '+(station(a.stationId)?name(station(a.stationId)):t('station')):''}`;
  let content='';
  if(companyState.section==='overview')content=`<div class="staff-summary">${[['Visible branches',data.branches.length],['Visible stations',data.stations.length],['Visible staff',data.members.length]].map(([label,count])=>`<article><span>${t(label)}</span><strong>${count}</strong></article>`).join('')}</div><section class="staff-panel"><header class="staff-section-head"><h2>${t('Company profile')}</h2>${cap.profile?button('data-company-edit','Edit company'):''}</header><dl class="company-details">${[['Company slug',c.slug],['Contact email',c.contactEmail||'—'],['Phone',c.phone||'—'],['Address',c.address||'—'],['Hold duration (minutes)',c.holdMinutes],[t('Home country'),countryName(c.countryCode,language)],[t('Operating countries'),[c.countryCode,...(c.operatingCountries||[])].map(code=>countryName(code,language)).join(', ')],['Timezone',c.timezone],['Default language',t(c.locale==='ar'?'Arabic':'English')]].map(([label,value])=>`<div><dt>${t(label)}</dt><dd><bdi>${e(value)}</bdi></dd></div>`).join('')}</dl><p class="staff-muted">${t('Company settings are saved. Real bookings and payments come in later sections.')}</p></section>`;
  if(companyState.section==='resources')content=`<div class="company-sections">${['branches','stations'].map(kind=>`<section class="staff-panel"><header class="staff-section-head"><h2>${t(kind==='branches'?'Branches':'Stations')}</h2>${(kind==='branches'?cap.branchCreate:cap.managedBranches.length>0)?button(`data-resource-create="${kind}"`,kind==='branches'?'Add branch':'Add station'):''}</header><div class="staff-grid">${data[kind].map(r=>`<article class="staff-record"><strong>${name(r)}</strong><p><bdi>${e(r.code)}</bdi>${r.branchId&&branch(r.branchId)?' · '+name(branch(r.branchId)):''}</p>${badge(r.active?'Active':'Inactive')}${kind==='stations'?`<p>${t('City')}: ${r.cityId&&data.cities.find(c=>c.id===r.cityId)?name(data.cities.find(c=>c.id===r.cityId)):t('Not assigned')}</p>`:''}<div class="staff-actions">${r.canEdit?button(`data-resource-edit="${kind}:${r.id}"`,'Edit'):''}</div></article>`).join('')||`<p>${t('No records to show.')}</p>`}</div></section>`).join('')}</div>`;
  if(companyState.section==='transfers')content=transferView(data,{e,language});
  if(companyState.section==='routes')content=routesView(data,{t,e,language});
  if(companyState.section==='fleet')content=fleetView(data,{t,e,language});
  if(companyState.section==='drivers')content=driversView(data,{t,e,language});
  if(companyState.section==='trips')content=tripsView(data,{t,e,language});
  if(companyState.section==='bookings')content=bookingsView(data,{t,e,language});
  if(companyState.section==='operations')return content=operationsView(data,{t,e,language}),`<p class="ops-company"><span>${name(c)}</span>${badge(c.status)}${countryButton}${settingsButton}${data.selectionCount>1||data.canCreate?button('data-company-back class="secondary"','All companies'):''}</p>`+approval+content;
  if(companyState.section==='luggage')content=luggageView(data,{t,e,language});
  if(companyState.section==='shipments')content=shipmentsView(data,{t,e,language});
  if(companyState.section==='finance')content=financeView(data,{t,e,language});
  if(companyState.section==='station'||companyState.section==='sessions')content=stationView(data,{t,e,language});
  if(companyState.section==='public')content=publicPageView(data,{t,e,language});
  if(companyState.section==='billing')content=billingView(data,{t,e,language});
  if(companyState.section==='branding')content=brandingView(data,{t,e,language});
  if(companyState.section==='members')content=`<section class="staff-panel"><header class="staff-section-head"><div><h2>${t('Company staff')}</h2><p>${t('Membership changes affect this company only.')}</p></div>${cap.memberCreate?button('data-member-create class="staff-primary"','Add staff member'):''}</header><div class="staff-grid staff-user-grid">${data.members.map(m=>`<article class="staff-record"><strong>${e(m.displayName)}</strong>${m.jobTitle?`<p class="staff-muted">${e(m.jobTitle)}</p>`:''}<p><bdi>${e(m.login)}</bdi>${m.phone?` · <bdi>${e(m.phone)}</bdi>`:''}</p>${badge(m.active&&m.accountActive?'Active':'Inactive')}<div class="staff-permissions">${m.assignments.map(a=>`<span class="staff-badge">${assignment(a)}</span>`).join('')}</div>${m.assignments.map(a=>data.roles.find(r=>r.id===a.roleId)).filter(r=>r?.personal).map(r=>`<p class="staff-muted" data-custom-summary>${r.permissions.map(p=>e(t(p))).join(' · ')}</p>`).join('')}<div class="staff-actions">${m.canEdit&&cap.memberCreate?button(`data-member-edit="${m.id}"`,'Edit membership'):''}${data.transfer?.ownerMember===m.id?badge('Payment owner'):
 cap.superAdministrator&&m.active&&m.accountActive?button(`data-transfer-owner="${m.id}"`,'Assign payment owner'):''}</div></article>`).join('')||`<p>${t('No records to show.')}</p>`}</div></section>`;
  if(companyState.section==='roles')content=`<section class="staff-panel"><header class="staff-section-head"><div><h2>${t('Company roles')}</h2><p>${t('These roles belong to this company. Scope stays fixed after creation.')}</p></div>${cap.roleManage?button('data-company-role-create','Create role'):''}</header><div class="staff-grid">${data.roles.filter(r=>!r.personal).map(r=>`<article class="staff-record"><strong>${e(t(r.displayName))}</strong><p>${t('Scope')}: ${t(r.scope)}</p>${badge(r.active?'Active':'Inactive')}<div class="staff-permissions">${r.permissions.map(p=>badge(p)).join('')||t('No permissions assigned')}</div><div class="staff-actions">${cap.roleManage?button(`data-company-role-edit="${r.id}"`,'Edit role'):''}</div></article>`).join('')}</div></section>`;
  if(companyState.section==='support')content=`<section class="staff-panel"><header class="staff-section-head"><div><h2>${t('Support access')}</h2><p>${t('Read-only access with a recorded reason, expiry and revocation. No financial access.')}</p></div>${cap.supportManage?button('data-support-create','Grant support access'):''}</header><div class="staff-grid">${data.grants.map(g=>`<article class="staff-record"><strong><bdi>${e(g.login)}</bdi></strong><p>${e(g.reason)}</p>${badge(g.revokedAt?'Revoked':g.active?'Active':'Expired')}<p>${t('Expires')}: ${e(when(g.expiresAt))}</p><div class="staff-permissions">${g.permissions.map(badge).join('')}</div><div class="staff-actions">${cap.supportManage&&g.active?button(`data-support-revoke="${g.id}"`,'Revoke access'):''}</div></article>`).join('')||`<p>${t('No support grants.')}</p>`}</div></section>`;
  if(companyState.section==='audit')content=`<section class="staff-panel"><h2>${t('Company audit')}</h2><p>${t('Latest 100 company events in your permitted scope.')}</p><div class="staff-table-wrap"><table class="staff-table"><thead><tr>${['Event','Actor ID','Target ID','Last active'].map(label=>`<th>${t(label)}</th>`).join('')}</tr></thead><tbody>${data.audit.map(a=>`<tr><td>${e(a.action)}</td><td><bdi>${e(a.actorId)}</bdi></td><td><bdi>${e(a.targetId)}</bdi></td><td>${e(when(a.occurredAt))}</td></tr>`).join('')}</tbody></table></div></section>`;
  return title+content;
}

export function bindCompanies(root,data,ctx){
  const {api,refresh,render,openForm,input,currentPassword,dialog,t,e}=ctx,language=ctx.language||document.documentElement.lang||'en';
  const select=(name,label,options,value='',required=true)=>`<label>${t(label)}<select name="${name}" ${required?'required':''}>${options.map(([id,title])=>`<option value="${e(id)}" ${id===value?'selected':''}>${e(title)}</option>`).join('')}</select></label>`;
  const names=row=>input('nameEn','English name','text',`maxlength="100" value="${e(row?.nameEn||'')}"`)+input('nameAr','Arabic name','text',`dir="rtl" maxlength="100" value="${e(row?.nameAr||'')}"`);
  const optional=(name,label,value='',max=300)=>`<label>${t(label)}<input name="${name}" maxlength="${max}" value="${e(value)}"></label>`;
  const enabled=row=>`<label class="staff-check"><input name="active" type="checkbox" ${row?.active!==false?'checked':''}>${t('Active')}</label>`;
  root.querySelectorAll('[data-company-open]').forEach(b=>b.onclick=()=>{companyState.id=b.dataset.companyOpen;companyState.section='operations';companyState.tripFrom='';void refresh();});
  root.querySelectorAll('[data-company-back]').forEach(b=>b.addEventListener('click',()=>{resetCompanies();void refresh();}));
  if(companyState.section==='transfers')bindTransfer(root,data,ctx);
  root.querySelectorAll('[data-transfer-owner]').forEach(b=>b.onclick=()=>{
    const member=data.members.find(m=>m.id===b.dataset.transferOwner);
    openForm('Assign payment owner',`<p><bdi>${e(member.displayName)}</bdi></p><p>${t('This person can publish the company’s receiving account and QR and appoint reviewers.')}</p>${currentPassword()}`,
      fields=>api('companies/'+data.company.id+'/transfer-owner','PUT',{memberId:member.id,expectedOwner:data.transfer.ownerMember,currentPassword:fields.get('currentPassword')}));
  });
  root.querySelectorAll('[data-company-section]').forEach(b=>b.onclick=()=>{companyState.section=b.dataset.companySection;render();});
  const groupToggles=root.querySelectorAll('[data-side-toggle]');
  groupToggles.forEach(button=>button.onclick=()=>{
    const open=button.getAttribute('aria-expanded')==='true'?null:button.dataset.sideToggle;
    saveSideGroup(data.company.id,open);
    groupToggles.forEach(toggle=>{
      const expanded=toggle.dataset.sideToggle===open;
      toggle.setAttribute('aria-expanded',String(expanded));
      toggle.nextElementSibling.inert=!expanded;
    });
  });
  root.querySelectorAll('[data-company-settings]').forEach(b=>b.onclick=()=>{const first=companySections(data.capabilities).find(r=>r[3]==='settings');if(!first)return;companyState.section=first[0];saveSideGroup(data.company.id,'settings');render();});
  const profileForm=row=>{
    const isSuper=data.company?data.capabilities.superAdministrator:data.canCreate;
    const home=row?.countryCode||'SD';
    const available=countries[home]||countries.SD;
    const selected=new Set(row?.operatingCountries||[]);
    const markets=countryOptions(language);
    const access=isSuper?`<fieldset class="staff-checks" data-company-country-access>
      <legend>${t('Additional operating countries')}</legend>
      <p class="staff-muted">${t('The home country is always included. Select any other countries this company can operate in.')}</p>
      <p class="staff-muted">${t('The first international corridor is Sudan and Egypt.')}</p>
      ${markets.map(([code,label])=>`<label data-country-option="${e(code)}" ${code===home?'hidden':''}>
        <input name="operatingCountry" type="checkbox" value="${e(code)}" ${selected.has(code)?'checked':''} ${code===home?'disabled':''}>${e(label)}
      </label>`).join('')}
    </fieldset>`:'';
    const companyFields=names(row)
      +(isSuper?input('slug','Company slug','text',`pattern="[a-z0-9]+(-[a-z0-9]+)*" maxlength="60" value="${e(row?.slug||'')}"`):'')
      +(row&&isSuper?select('status','Approval status',['pending','approved','suspended','archived'].map(v=>[v,t(v)]),row.status):'')
      +optional('contactEmail','Contact email',row?.contactEmail||'',254)
      +optional('phone','Phone',row?.phone||'',40)
      +optional('address','Address',row?.address||'')
      +input('holdMinutes','Hold duration (minutes, at most 180)','number',`min="5" max="180" value="${row?.holdMinutes||120}"`)
      +(isSuper?select('countryCode','Home country',markets,home):'')+access
      +input('timezone','Timezone','text',`value="${e(row?.timezone||available[2])}"`)
      +input('currency','Currency','text',`maxlength="3" pattern="[A-Za-z]{3}" value="${e(row?.currency||available[1])}"`)
      +select('locale','Default language',[['en',t('English')],['ar',t('Arabic')]],row?.locale||'en')+currentPassword();
    openForm(row?'Edit company':'Create company',companyFields,async form=>{
      const values=Object.fromEntries(form);
      delete values.operatingCountry;
      if(isSuper)values.operatingCountries=form.getAll('operatingCountry');
      values.holdMinutes=Number(values.holdMinutes);
      const result=await api('companies'+(row?'/'+row.id:''),row?'PATCH':'POST',{...values,...(row?{version:row.version}:{})});
      companyState.id=result.id;
      return result;
    });
    const homeSelect=dialog.querySelector('[name="countryCode"]');
    if(homeSelect)homeSelect.addEventListener('change',()=>{
      dialog.querySelectorAll('[data-country-option]').forEach(label=>{
        const isHome=label.dataset.countryOption===homeSelect.value;
        label.hidden=isHome;
        label.querySelector('input').disabled=isHome;
      });
    });
  };
  root.querySelector('[data-company-create]')?.addEventListener('click',()=>profileForm());
  root.querySelectorAll('[data-company-edit]').forEach(node=>node.addEventListener('click',()=>profileForm(data.company)));
  applyBrand(root,data);
  if(!data.company)return;
  const cid=data.company.id,cap=data.capabilities,path='companies/'+cid;
  const section=companyState.section,resources=sectionResources(data,section);
  if(resources.length){
    let loads=sectionLoads.get(data);
    if(!loads){loads=new Map();sectionLoads.set(data,loads);}
    const start=()=>{
      const load={failed:false};
      loads.set(section,load);
      const base='companies/'+data.company.id+'/';
      load.ready=Promise.all(resources.map(async([key,path])=>[key,await api(base+path)])).then(
        entries=>Object.assign(data,Object.fromEntries(entries)),()=>{load.failed=true;}
      ).finally(()=>{if(!load.failed)loads.delete(section);if(ctx.isCurrent()&&companyState.section===section)render();});
    };
    const retry=root.querySelector('[data-company-section-retry]');
    if(retry)retry.onclick=()=>{start();render();};
    else if(!loads.has(section))start();
    return;
  }
  if(companyState.section==='routes')bindRoutes(root,data,ctx);
  if(companyState.section==='fleet')bindFleet(root,data,ctx);
  if(companyState.section==='drivers')bindDrivers(root,data,ctx);
  if(companyState.section==='trips')bindTrips(root,data,{...ctx,setTripFrom:value=>{companyState.tripFrom=value;void refresh();}});
  if(companyState.section==='bookings')bindBookings(root,data,ctx);
  if(companyState.section==='operations')bindOperations(root,data,{...ctx,openSection:async(id,then)=>{companyState.section=id;render();await sectionLoads.get(data)?.get(id)?.ready;if(ctx.isCurrent()&&companyState.section===id)then?.();}});
  if(companyState.section==='luggage')bindLuggage(root,data,ctx);
  if(companyState.section==='shipments')bindShipments(root,data,ctx);
  if(companyState.section==='finance')bindFinance(root,data,ctx);
  if(companyState.section==='station'||companyState.section==='sessions')bindStation(root,data,{...ctx,mode:companyState.section,editStation:id=>resourceForm('stations',data.stations.find(r=>r.id===id)),goToBooking:id=>{openBookingNext(id);companyState.section='bookings';render();}});
  if(companyState.section==='public')bindPublicPage(root,data,ctx);
  if(companyState.section==='billing')bindBilling(root,data,ctx);
  if(companyState.section==='branding')bindBranding(root,data,ctx);
  const resourceForm=(kind,row)=>{
    const branches=data.branches.filter(b=>b.active&&(cap.managedBranches.includes(b.id)||row?.branchId===b.id));
    openForm(row?'Edit':kind==='branches'?'Add branch':'Add station',names(row)+input('code','Code','text',`maxlength="40" pattern="[A-Za-z0-9_-]+" value="${e(row?.code||'')}"`)+(kind==='stations'?(row?`<input name="branchId" type="hidden" value="${e(row.branchId)}"><p>${t('Branch')}: ${e(data.branches.find(b=>b.id===row.branchId)?.nameEn||'')}</p>`:select('branchId','Branch',[['',t('Choose branch')],...branches.map(b=>[b.id,b.nameEn+' / '+b.nameAr])],''))+optional('address','Address',row?.address||'')+select('cityId','City',[['',t('Not assigned')],...(data.cities||[]).filter(c=>c.active||c.id===row?.cityId).map(c=>[c.id,c.nameEn+' / '+c.nameAr])],row?.cityId||'',false):'')+(cap.branchCreate?enabled(row):'')+currentPassword(),f=>api(path+'/'+kind+(row?'/'+row.id:''),row?'PATCH':'POST',{...Object.fromEntries(f),...(kind==='stations'?{cityId:f.get('cityId')||null}:{}),active:cap.branchCreate?f.has('active'):row?.active!==false,...(row?{version:row.version}:{})}));
  };
  root.querySelectorAll('[data-resource-create]').forEach(b=>b.onclick=()=>resourceForm(b.dataset.resourceCreate));
  root.querySelectorAll('[data-resource-edit]').forEach(b=>b.onclick=()=>{const [kind,id]=b.dataset.resourceEdit.split(':');resourceForm(kind,data[kind].find(r=>r.id===id));});
  const memberForm=row=>{
    const access=accessEditor(data,{t,e});
    openForm(row?'Edit membership':'Add staff member',input('displayName','Display name','text',`maxlength="100" value="${e(row?.displayName||'')}"`)+`<label>${t('Job title (optional)')}<input name="jobTitle" type="text" maxlength="80" value="${e(row?.jobTitle||'')}" placeholder="${e(t('e.g. Station agent'))}"></label><label>${t('Work phone (optional)')}<input name="phone" type="tel" inputmode="tel" maxlength="20" autocomplete="off" value="${e(row?.phone||'')}" placeholder="+${e((countries[data?.company?.countryCode]||countries.SD)[0])} …"></label>`+(row?enabled(row):input('login','Email','email','maxlength="254"')+(cap.superAdministrator?`<label class="staff-check"><input name="existing" type="checkbox">${t('Link an existing account')}</label>`:''))+access.html(row?.assignments)+currentPassword(),f=>api(path+'/members'+(row?'/'+row.id:''),row?'PATCH':'POST',{displayName:f.get('displayName'),jobTitle:f.get('jobTitle'),phone:f.get('phone'),assignments:access.read(dialog),currentPassword:f.get('currentPassword'),...(row?{active:f.has('active'),version:row.version}:{login:f.get('login'),existing:f.has('existing')})}));
    access.bind(dialog);
  };
  root.querySelector('[data-member-create]')?.addEventListener('click',()=>memberForm());root.querySelectorAll('[data-member-edit]').forEach(b=>b.onclick=()=>memberForm(data.members.find(m=>m.id===b.dataset.memberEdit)));
  const checks=(codes,selected=[])=>`<fieldset class="staff-checks"><legend>${t('Permissions')}</legend>${codes.map(p=>`<label><input name="permissions" type="checkbox" value="${p}" ${selected.includes(p)?'checked':''}>${e(t(p))}</label>`).join('')}</fieldset>`;
  const roleForm=row=>openForm(row?'Edit role':'Create role',input('displayName','Display name','text',`maxlength="100" value="${e(row?.displayName||'')}"`)+(row?enabled(row):select('scope','Scope',['company','branch','station'].map(v=>[v,t(v)]),'company'))+checks(data.permissions,row?.permissions)+`<p class="staff-muted">${t('Roles with any company permission also get Company profile: read, so the person can open the company workspace. Driver-only roles use the Driver app.')}</p>`+currentPassword(),f=>api(path+'/roles'+(row?'/'+row.id:''),row?'PATCH':'POST',{displayName:f.get('displayName'),permissions:f.getAll('permissions'),currentPassword:f.get('currentPassword'),...(row?{active:f.has('active'),version:row.version}:{scope:f.get('scope')})}));
  root.querySelector('[data-company-role-create]')?.addEventListener('click',()=>roleForm());root.querySelectorAll('[data-company-role-edit]').forEach(b=>b.onclick=()=>roleForm(data.roles.find(r=>r.id===b.dataset.companyRoleEdit)));
  root.querySelector('[data-support-create]')?.addEventListener('click',()=>openForm('Grant support access',input('login','Support email','email','maxlength="254"')+input('reason','Reason','text','maxlength="300"')+input('hours','Duration (hours)','number','min="1" max="24" value="1"')+checks(['company.profile.read','company.resources.read','company.audit.read','company.routes.read'],['company.profile.read'])+currentPassword(),f=>api(path+'/support','POST',{login:f.get('login'),reason:f.get('reason'),hours:Number(f.get('hours')),permissions:f.getAll('permissions'),currentPassword:f.get('currentPassword')})));
  root.querySelectorAll('[data-support-revoke]').forEach(b=>b.onclick=()=>openForm('Revoke access',currentPassword(),f=>api(path+'/support/'+b.dataset.supportRevoke,'DELETE',{currentPassword:f.get('currentPassword')})));
}

// D73: a person's access rows, shared by Company staff and Users > Create user. Each row is a ready role or
// "Custom permissions" for this person only, which the server keeps as their personal role. Only people who
// manage roles company-wide may set custom permissions; others keep or remove them.
export function accessEditor(data,{t,e}){
  const cap=data.capabilities,custom=Boolean(cap.roleManage),roleOf=id=>data.roles.find(r=>r.id===id);
  const select=(name,label,options,value='',required=true)=>`<label>${t(label)}<select name="${name}" ${required?'required':''}>${options.map(([id,title])=>`<option value="${e(id)}" ${id===value?'selected':''}>${e(title)}</option>`).join('')}</select></label>`;
  const ready=data.roles.filter(r=>r.active&&!r.personal&&(r.scope==='company'?cap.memberCompanyScope:r.scope==='branch'?cap.memberBranches.length>0:cap.memberStations.length>0));
  const branches=data.branches.filter(b=>b.active&&cap.memberBranches.includes(b.id)),stations=data.stations.filter(s=>s.active&&cap.memberStations.includes(s.id));
  const row=a=>{
    const own=a&&roleOf(a.roleId)?.personal?roleOf(a.roleId):null,value=own&&custom?'custom':a?.roleId||'';
    const options=[['',t('Choose role')],...ready.map(r=>[r.id,t(r.displayName)]),...(own&&!custom?[[own.id,t('Custom permissions')]]:[]),...(custom?[['custom',t('Custom permissions (this person only)')]]:[])];
    const ticks=custom?`<fieldset class="staff-checks" data-custom-permissions hidden><legend>${t('Permissions')}</legend>${data.permissions.map(p=>`<label><input type="checkbox" value="${e(p)}" ${own?.permissions.includes(p)?'checked':''}>${e(t(p))}</label>`).join('')}</fieldset>`:'';
    const fixed=own&&!custom?`<p class="staff-muted">${own.permissions.map(p=>e(t(p))).join(' · ')}</p><p class="staff-muted">${t('Only a company administrator can change custom permissions.')}</p>`:'';
    return `<div class="company-assignment" data-assignment>${select('roleId','Company roles',options,value)}${select('branchId','Branch',[['',t('Choose branch')],...branches.map(b=>[b.id,b.nameEn+' / '+b.nameAr])],a?.branchId||'',false)}${select('stationId','Station',[['',t('Choose station')],...stations.map(s=>[s.id,s.nameEn+' / '+s.nameAr])],a?.stationId||'',false)}<p class="staff-muted" data-custom-hint hidden>${t('Leave Branch empty for the whole company, or Station empty for the whole branch.')}</p>${ticks}${fixed}<button type="button" data-remove-assignment>${t('Remove assignment')}</button></div>`;
  };
  // A role fixes where it applies; custom permissions apply to the company, one branch or one station.
  const update=el=>{
    const value=el.querySelector('[name=roleId]').value,isCustom=value==='custom',scope=isCustom?'custom':roleOf(value)?.scope,branch=el.querySelector('[name=branchId]'),station=el.querySelector('[name=stationId]');
    branch.disabled=!scope||scope==='company';branch.required=scope==='branch'||scope==='station';if(branch.disabled)branch.value='';branch.options[0].text=t(isCustom?'Whole company':'Choose branch');
    station.disabled=!(scope==='station'||(isCustom&&branch.value));station.required=scope==='station';if(station.disabled)station.value='';
    const keep=station.value,usable=stations.filter(s=>s.branchId===branch.value);
    station.replaceChildren(new Option(t(isCustom?'Whole branch':'Choose station'),''),...usable.map(s=>new Option(s.nameEn+' / '+s.nameAr,s.id)));station.value=usable.some(s=>s.id===keep)?keep:'';
    el.querySelector('[data-custom-permissions]')?.toggleAttribute('hidden',!isCustom);el.querySelector('[data-custom-hint]').toggleAttribute('hidden',!isCustom);
  };
  const bindRow=el=>{el.querySelector('[data-remove-assignment]').onclick=()=>el.remove();el.querySelector('[name=roleId]').onchange=()=>update(el);el.querySelector('[name=branchId]').onchange=()=>update(el);update(el);};
  return {
    html:rows=>`<p class="staff-muted">${t('Assign only roles and resources within your own access.')}</p><div data-assignments>${(rows?.length?rows:[null]).map(row).join('')}</div><button type="button" data-add-assignment>${t('Add assignment')}</button>`,
    bind:box=>{box.querySelectorAll('[data-assignment]').forEach(bindRow);box.querySelector('[data-add-assignment]').onclick=()=>{if(box.querySelectorAll('[data-assignment]').length>=10)return;box.querySelector('[data-assignments]').insertAdjacentHTML('beforeend',row());bindRow(box.querySelector('[data-assignment]:last-child'));};},
    read:box=>[...box.querySelectorAll('[data-assignment]')].map(el=>{
      const value=el.querySelector('[name=roleId]').value,branchId=el.querySelector('[name=branchId]').value||null,stationId=el.querySelector('[name=stationId]').value||null;
      if(value!=='custom')return {roleId:value,branchId,stationId};
      const permissions=[...el.querySelectorAll('[data-custom-permissions] input:checked')].map(i=>i.value);if(!permissions.length)throw Error('CHOOSE_PERMISSIONS');
      return {permissions,branchId,stationId};
    }),
  };
}

// D65: company sections for the sidebar, in the owner's order, filtered by permission.
export function companySections(cap){
  return [
    ['operations','Overview',cap.operations,'main','grid'],['trips','Trips',cap.tripsRead,'planning','calendar'],['routes','Routes',cap.routesRead,'planning','pin'],
    ['drivers','Drivers',cap.driversRead,'planning','person'],['fleet','Vehicles',cap.fleetRead,'planning','bus'],
    ['bookings','Bookings',cap.bookingsRead,'sales','ticket'],['transfers','Transfer payments',cap.transfers,'sales','ticket'],['finance','Reports',cap.financeRead,'sales','chart'],
    ['sessions','Sessions',cap.stationScreen,'operations','clock'],['station','Station',cap.stationScreen,'operations','counter'],['luggage','Luggage',cap.luggage||cap.luggageResolve,'operations','bag'],['shipments','Shipments',cap.shipments||cap.shipmentsResolve||cap.shipmentPrices,'operations','box'],
    ['overview','Company profile',true,'settings','building'],['resources','Branches & stations',true,'settings','pin'],['public','Public page',cap.profile,'settings','globe'],['branding','Brand & theme',cap.profile,'settings','palette'],['billing','Plan & contract',cap.billing,'settings','doc'],
    ['members','Company staff',cap.membersRead,'settings','people'],['roles','Company roles',cap.rolesRead,'settings','shield'],['support','Support access',cap.supportRead,'settings','key'],['audit','Company audit',cap.auditRead,'settings','list'],
  ].filter(r=>r[2]);
}
const sideIcons={clock:'M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM12 7v5l3 2',palette:'M12 3a9 9 0 1 0 0 18c1.1 0 1.5-.8 1.5-1.5 0-.9-.7-1.3-.7-2.1 0-.8.7-1.4 1.6-1.4H17a4 4 0 0 0 4-4c0-5-4-9-9-9zM7.5 11.5h.01M10 7.5h.01M15 7.5h.01',doc:'M7 3h7l5 5v13H7zM14 3v5h5M10 13h6M10 17h6',grid:'M4 4h7v7H4zM13 4h7v7h-7zM4 13h7v7H4zM13 13h7v7h-7z',calendar:'M4 6h16v14H4zM4 10h16M8 3v4M16 3v4',pin:'M12 21s7-6.1 7-12a7 7 0 1 0-14 0c0 5.9 7 12 7 12zM12 11a2 2 0 1 0 0-4 2 2 0 0 0 0 4',ticket:'M4 6h16v4a2 2 0 0 0 0 4v4H4v-4a2 2 0 0 0 0-4zM14 6v12',person:'M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8M4 21a8 8 0 0 1 16 0',bus:'M5 17V6a3 3 0 0 1 3-3h8a3 3 0 0 1 3 3v11M5 13h14M7 17v3M17 17v3',chart:'M5 20V10M12 20V4M19 20v-7',counter:'M3 10h18M5 10v10h14V10M8 6h8l2 4H6z',bag:'M6 8h12l-1 12H7zM9 8V6a3 3 0 0 1 6 0v2',box:'M3 7l9-4 9 4v10l-9 4-9-4zM3 7l9 4 9-4M12 11v10',building:'M4 21V5l8-3 8 3v16M9 9h1M14 9h1M9 13h1M14 13h1M10 21v-4h4v4',globe:'M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18M3 12h18M12 3a14 14 0 0 1 0 18M12 3a14 14 0 0 0 0 18',people:'M16 19v-1a4 4 0 0 0-8 0v1M12 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6',shield:'M12 3l8 3v6c0 5-3.4 8.4-8 9-4.6-.6-8-4-8-9V6z',key:'M15 7a4 4 0 1 1-3.5 6L5 19.5V22H2v-3l6.5-6.5A4 4 0 0 1 15 7',list:'M8 6h12M8 12h12M8 18h12M4 6h.01M4 12h.01M4 18h.01',gear:'M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z',chevron:'m6 9 6 6 6-6',back:'m15 6-6 6 6 6'};
const sideIcon=name=>`<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="${sideIcons[name]}"/></svg>`;
// Which sidebar groups a person opened or closed, per company, on this device only.
const sideKey=cid=>'safeer.staff.side.'+cid;
const sidePreferences=new Map();
function sideGroupPreference(cid){
  if(!sidePreferences.has(cid)){
    let saved=null;
    try{saved=JSON.parse(localStorage.getItem(sideKey(cid)));}catch{/* Use the in-memory preference. */}
    sidePreferences.set(cid,saved);
  }
  return sidePreferences.get(cid);
}
function saveSideGroup(cid,open){
  const preference={section:companyState.section,open};
  sidePreferences.set(cid,preference);
  try{localStorage.setItem(sideKey(cid),JSON.stringify(preference));}catch{/* This session still keeps the preference. */}
}
export function companySidebar(data,{t,e,language},prefix=''){
  if(!data?.company)return '';
  const sections=companySections(data.capabilities),current=sections.some(([id])=>id===companyState.section)?companyState.section:sections[0][0];
  const item=([id,label,,,icon])=>`<button type="button" data-company-section="${id}" ${current===id?'aria-current="page"':''}>${sideIcon(icon)}<span>${t(label)}</span></button>`;
  // D95: sections in dropdown groups. Each person sees only the sections their access in this company allows; a group with none is left out.
  const preference=sideGroupPreference(data.company.id),currentGroup=sections.find(r=>r[0]===current)?.[3];
  const groups=sections.map(r=>r[3]).filter(key=>key!=='main');
  const open=preference?.section===current&&(preference.open===null||groups.includes(preference.open))
    ?preference.open:groups.includes(currentGroup)?currentGroup:groups[0];
  const group=(key,label,icon)=>{const rows=sections.filter(r=>r[3]===key);if(!rows.length)return '';if(!label)return `<nav class="staff-nav company-side-nav" aria-label="${t('Company workspace')}">${rows.map(item).join('')}</nav>`;
   const expanded=key===open;
   return `<div class="company-side-group${key==='settings'?' is-settings':''}" data-side-group="${key}"><button type="button" class="company-side-toggle" data-side-toggle="${key}" aria-expanded="${expanded}" aria-controls="${prefix}side-group-${key}">${sideIcon(icon)}<span>${t(label)}</span><small class="company-side-count">${rows.length}</small>${sideIcon('chevron')}</button><div class="company-side-panel" id="${prefix}side-group-${key}" ${expanded?'':'inert'}><div><nav class="staff-nav company-side-nav" aria-label="${t(label)}">${rows.map(item).join('')}</nav></div></div></div>`;};
  const logo=companyLogoUrl(data.company.id,data.branding);
  return `<p class="company-side-name${logo?' has-logo':''}">${logo?`<img src="${logo}" alt="" width="28" height="28">`:''}<span>${e(language==='ar'?data.company.nameAr:data.company.nameEn)}</span></p>${group('main','')}${group('planning','Planning','calendar')}${group('sales','Sales','ticket')}${group('operations','Operations','counter')}${group('settings','Settings','gear')}${data.selectionCount>1||data.canCreate?`<button type="button" class="company-side-back" data-company-back>${sideIcon('back')}<span>${t('All companies')}</span></button>`:''}`;
}
