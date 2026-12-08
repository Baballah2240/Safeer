// D146: the Super Administrator's Countries page (sidebar). The list of served countries and their setup (D145),
// and for one country its details and companies; a company opens its full workspace, where everything can be edited.
import {formatMinor} from './finance-format.mjs';
import {countryName} from './countries.js';
import {legalCountries} from './legal-countries.js';
import {toMinor,fromMinor,percent} from './billing.js';
export const countryState={code:null};
export async function loadCountries(api){
 const list=await api('platform/countries'),code=countryState.code&&list.items.some(x=>x.countryCode===countryState.code)?countryState.code:null;
 return {countries:list,prices:{items:list.items.filter(x=>x.price).map(x=>x.price)},country:code,companies:code?await api('platform/countries/'+code+'/companies'):null};
}
// D141: standard price per served country. A new company's plan form starts from it.
// D145: every country Safeer serves and how far it is set up: currency and decimals, phone code, time zone,
// companies, online payment provider (and whether its keys are on the server), legal pages and the standard price.
function countriesView(list,{t,e,language}){
 const rows=list.items.map(x=>({...x,name:countryName(x.countryCode,language)})).sort((a,b)=>a.name.localeCompare(b.name,language));
 const pay=x=>x.cardProvider?`<span class="staff-badge ${x.cardReady?'good':''}">${e(x.cardProvider==='paymob'?'Paymob':'MyFatoorah')} · ${t(x.cardReady?'Ready':'Keys not set')}</span>`:`<span class="staff-muted">${t('Station only')}</span>`;
 const legal=x=>`<a href="/privacy?lang=${language}&country=${e(x.countryCode)}" target="_blank" rel="noopener">${t(legalCountries[x.countryCode]?.live?'Live':'Draft')}</a>`;
 const price=x=>x.price?`<bdi>${e(formatMinor(x.price.monthlyFeeMinor,language,x.price.currency))}</bdi> + <bdi>${e(percent(x.price.commissionBps))}</bdi>`:`<span class="staff-muted">${t('Not set')}</span>`;
 return `<section class="staff-panel" id="country-prices"><header class="staff-section-head"><div><h2>${t('Countries')}</h2><p>${t("Every country Safeer serves and how far it is set up. A company without a plan starts from its country's standard price; its own plan and contract can still differ.")}</p></div></header><div class="staff-table-wrap"><table class="staff-table platform-countries"><thead><tr><th>${t('Country')}</th><th>${t('City creation')}</th><th>${t('Currency')}</th><th>${t('Phone code')}</th><th>${t('Time zone')}</th><th>${t('Companies')}</th><th>${t('Online payment')}</th><th>${t('Legal pages')}</th><th>${t('Standard price')}</th><th></th></tr></thead><tbody>${rows.map(x=>`<tr data-country="${e(x.countryCode)}"><td><button type="button" class="staff-link" data-country-open="${e(x.countryCode)}"><strong>${e(x.name)}</strong></button></td><td><span class="staff-badge">${t(x.cityCreationOpen?'Open':'Closed')}</span></td><td><bdi>${e(x.currency)}</bdi> <small class="staff-muted">${x.digits} ${t('decimals')}</small></td><td><bdi>+${e(x.calling)}</bdi></td><td><bdi>${e(x.timezone)}</bdi></td><td>${x.approved} / ${x.companies}</td><td>${pay(x)}</td><td>${legal(x)}</td><td>${price(x)}</td><td><button data-country-price="${e(x.countryCode)}">${t(x.price?'Edit':'Set price')}</button></td></tr>`).join('')}</tbody></table></div><p class="staff-muted">${t('Companies: approved / all. Online payment needs the provider keys on the server; other countries pay at the station. Legal pages stay Draft until a local lawyer has checked them.')}</p></section>`;
}
function countryDetail(data,{t,e,language}){
 const x=data.countries.items.find(r=>r.countryCode===data.country),name=countryName(x.countryCode,language),cos=data.companies.items;
 const facts=[['City creation',t(x.cityCreationOpen?'Open':'Closed')],['Country notes',e(x.notes||t('Not set'))],['Currency',`<bdi>${e(x.currency)}</bdi> · ${x.digits} ${t('decimals')}`],['Phone code',`<bdi>+${e(x.calling)}</bdi>`],['Time zone',`<bdi>${e(x.timezone)}</bdi>`],['Online payment',x.cardProvider?`${e(x.cardProvider==='paymob'?'Paymob':'MyFatoorah')} · ${t(x.cardReady?'Ready':'Keys not set')}`:t('Station only')],['Legal pages',`<a href="/privacy?lang=${language}&country=${e(x.countryCode)}" target="_blank" rel="noopener">${t(legalCountries[x.countryCode]?.live?'Live':'Draft')}</a>`],['Standard price',x.price?`<bdi>${e(formatMinor(x.price.monthlyFeeMinor,language,x.price.currency))}</bdi> + <bdi>${e(percent(x.price.commissionBps))}</bdi>`:t('Not set')]];
 const name2=c=>e(language==='ar'?c.nameAr:c.nameEn);
 return `<section class="staff-welcome"><div><p class="staff-eyebrow">${t('Countries')}</p><h1>${e(name)}</h1><p>${t('The setup for this country and every company in it. Open a company to see and change everything about it.')}</p></div><div class="staff-actions"><button type="button" data-country-back>${t('All countries')}</button><button type="button" data-country-toggle>${t(x.cityCreationOpen?'Close country':'Open country')}</button><button type="button" data-country-edit>${t('Edit country')}</button><button type="button" data-country-price="${e(x.countryCode)}">${t(x.price?'Edit price':'Set price')}</button></div></section>
<section class="staff-panel"><dl class="staff-summary country-facts">${facts.map(([k,v])=>`<div><dt>${t(k)}</dt><dd>${v}</dd></div>`).join('')}</dl></section>
<section class="staff-panel" id="country-companies"><h2>${t('Companies')} <span class="staff-badge">${cos.length}</span></h2>${cos.length?`<div class="staff-grid">${cos.map(c=>`<article class="staff-record"><strong>${name2(c)}</strong><div><span class="staff-badge">${t(c.status)}</span> <span class="staff-badge">${t(c.listed?'Listed':'Not listed')}</span></div><p class="staff-muted"><bdi>${e(c.currency)}</bdi> · <bdi>${e(c.timezone)}</bdi></p><p>${c.branches} ${t('branches')} · ${c.staff} ${t('staff')} · ${c.upcomingTrips} ${t('upcoming trips')}</p><button type="button" class="staff-primary" data-country-company="${e(c.id)}">${t('Open company')}</button></article>`).join('')}</div>`:`<p class="staff-muted">${t("No company is set to this country yet. Set a company's country in its profile.")}</p>`}</section>`;
}
export function countriesPage(data,ctx){if(!data?.countries)return '';return data.country&&data.companies?countryDetail(data,ctx):`<section class="staff-welcome"><div><p class="staff-eyebrow">${ctx.t('Super Administrator')}</p><h1>${ctx.t('Countries')}</h1><p>${ctx.t('Open a country to see its setup and companies.')}</p></div></section>`+countriesView(data.countries,ctx);}
export function bindCountriesPage(root,data,{api,refresh,openForm,currentPassword,t,e,openCompany}){
 root.querySelectorAll('[data-country-open]').forEach(b=>b.onclick=()=>{countryState.code=b.dataset.countryOpen;void refresh();});
 const selected=data.countries.items.find(x=>x.countryCode===data.country);
 const save=(open,notes,f)=>api('platform/countries/'+selected.countryCode,'PUT',
  {cityCreationOpen:open,notes,version:selected.version,currentPassword:f.get('currentPassword')});
 root.querySelector('[data-country-toggle]')?.addEventListener('click',()=>{
  const open=!selected.cityCreationOpen,title=open?'Open country':'Close country';
  openForm(title,`<p>${t(open?'Allow new cities in this country.':'Prevent new cities in this country. Existing cities and trips stay available.')}</p>`+currentPassword(),
   f=>save(open,selected.notes,f),{submit:title});
 });
 root.querySelector('[data-country-edit]')?.addEventListener('click',()=>{
  openForm('Edit country',`<label>${t('Country notes')}<textarea name="notes" maxlength="500">${e(selected.notes)}</textarea></label>`+currentPassword(),
   f=>save(selected.cityCreationOpen,f.get('notes'),f));
 });
 root.querySelector('[data-country-back]')?.addEventListener('click',()=>{countryState.code=null;void refresh();});
 root.querySelectorAll('[data-country-company]').forEach(b=>b.onclick=()=>openCompany(b.dataset.countryCompany));
 root.querySelectorAll('[data-country-price]').forEach(b=>b.onclick=()=>{const code=b.dataset.countryPrice,p=data.prices.items.find(x=>x.countryCode===code);
  openForm('Prices by country',`<p><strong>${e(countryName(code,document.documentElement.lang))}</strong></p><div class="billing-form-grid"><label>${t('Monthly fee')}<input name="fee" inputmode="decimal" dir="ltr" required pattern="[0-9][0-9,]*(\\.[0-9]{1,3})?" maxlength="16" value="${e(p?fromMinor(p.monthlyFeeMinor,p.currency):'')}"></label><label>${t('Currency')}<input name="currency" dir="ltr" required maxlength="3" pattern="[A-Za-z]{3}" value="${e(p?.currency||'')}"></label><label>${t('Commission (%)')}<input name="commission" type="number" dir="ltr" required min="0" max="50" step="0.01" value="${e(p?String(p.commissionBps/100):'')}"></label></div>`+currentPassword(),
   f=>api('platform/country-prices/'+code,'PUT',{monthlyFeeMinor:toMinor(f.get('fee'),String(f.get('currency')).toUpperCase()),commissionBps:Math.round(Number(f.get('commission'))*100),currency:String(f.get('currency')).toUpperCase(),version:p?.version??0,currentPassword:f.get('currentPassword')}));});
}
