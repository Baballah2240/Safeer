import {Injectable} from '@nestjs/common';
import {randomUUID} from 'node:crypto';
import type {PoolClient} from 'pg';
import {Database} from './database.js';
import {IdentityService,type Principal} from './identity.service.js';
import {body,text,login,uuid,version,list,secret,hashPassword,fail} from './security.js';
import {countries,defaultCountry} from './countries.js';
import {mobileNumber} from './reservation.service.js';

const permissionCodes=['company.profile.read','company.profile.manage','company.resources.read','company.resources.manage','company.members.read','company.members.manage','company.roles.read','company.roles.manage','company.audit.read','company.routes.read','company.routes.manage','company.fleet.read','company.fleet.manage','company.drivers.read','company.drivers.manage','company.trips.read','company.trips.manage','company.bookings.read','company.bookings.manage','company.luggage.operate','company.luggage.resolve','company.shipments.operate','company.shipments.resolve','company.shipments.prices','company.ticketing.operate','company.payments.late','company.sessions.manage','company.driver.operate','company.journeys.manage','company.finance.read'];
const supportCodes=['company.profile.read','company.resources.read','company.audit.read','company.routes.read'];
type Assignment={roleId:string|null;branchId:string|null;stationId:string|null;scope:string;permissions:string[]|null};
const optional=(value:unknown,max:number)=>value===undefined?'':text(value,0,max);
const active=(value:unknown)=>{if(typeof value!=='boolean')fail('INVALID_INPUT');return value;};
const code=(value:unknown)=>{const s=text(value,1,40).toUpperCase();if(!/^[A-Z0-9_-]+$/.test(s))fail('INVALID_INPUT');return s;};
// D72: a company time zone must be a named region both JavaScript and PostgreSQL know. PostgreSQL reads a
// numeric offset such as "+03:00" in POSIX form (west of UTC), the opposite of JavaScript, which would move
// every departure by hours; an unknown name would fail every later trip write.
const zonePattern=/^(UTC|[A-Za-z]+(?:\/[A-Za-z0-9_+-]+){1,2})$/;
async function knownZone(c:PoolClient,timezone:string){if(!(await c.query('SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name=$1',[timezone])).rowCount)fail('INVALID_TIMEZONE');}
function settings(data:Record<string,unknown>){
 const holdMinutes=data.holdMinutes;if(typeof holdMinutes!=='number'||!Number.isSafeInteger(holdMinutes)||holdMinutes<5||holdMinutes>180)fail('INVALID_INPUT');
 const timezone=text(data.timezone,1,80);if(!zonePattern.test(timezone))fail('INVALID_TIMEZONE');try{new Intl.DateTimeFormat('en',{timeZone:timezone});}catch{fail('INVALID_TIMEZONE');}
 if(typeof data.locale!=='string'||!['en','ar'].includes(data.locale))fail('INVALID_INPUT');
 // D135: country and currency are optional for older clients; a missing value keeps the current one (Sudan, SDG for new companies).
 const countryCode=data.countryCode===undefined?undefined:String(data.countryCode);if(countryCode!==undefined&&!Object.hasOwn(countries,countryCode))fail('INVALID_COUNTRY');
 const currency=data.currency===undefined?undefined:String(data.currency).toUpperCase();if(currency!==undefined&&!/^[A-Z]{3}$/.test(currency))fail('INVALID_INPUT');
 return {holdMinutes,timezone,locale:String(data.locale),countryCode,currency};
}
function operatingCountries(value:unknown){
 if(value===undefined)return undefined;
 return list(value,item=>{
  const code=text(item,2,2);
  if(!Object.hasOwn(countries,code))fail('INVALID_COUNTRY');
  return code;
 }).sort();
}
function permissions(value:unknown){const result=list(value,x=>text(x,1,80));if(result.some(p=>!permissionCodes.includes(p)))fail('INVALID_PERMISSION');return result;}
// D69: working permissions also open the company workspace; driver-only sets use the Driver app.
const withProfile=(requested:string[])=>requested.some(x=>x!=='company.driver.operate')&&!requested.includes('company.profile.read')?[...requested,'company.profile.read']:requested;
// D73: permissions given straight to one person are kept as that person's own company role, so every
// existing check (company_can, row-level security, assignment_allowed, the last-administrator guard) applies.
const personal=(code:unknown)=>typeof code==='string'&&code.startsWith('personal_');

@Injectable()
export class CompanyService {
 constructor(private readonly db:Database,private readonly identity:IdentityService){}
 private async run<T>(token:string,action:(c:PoolClient,p:Principal)=>Promise<T>,write=false){
  return this.db.transaction(async c=>{const p=await this.identity.principal(c,token);await c.query("SELECT set_config('safeer.session_token',$1,true)",[token]);return action(c,p);},write);
 }
 private async can(c:PoolClient,cid:string,perm:string,bid:string|null=null,sid:string|null=null){return Boolean((await c.query('SELECT safeer.company_can($1,$2,$3,$4) AS ok',[cid,perm,bid,sid])).rows[0].ok);}
 private async has(c:PoolClient,cid:string,perm:string){return Boolean((await c.query('SELECT safeer.company_has($1,$2) AS ok',[cid,perm])).rows[0].ok);}
 private async need(c:PoolClient,cid:string,perm:string,bid:string|null=null,sid:string|null=null){if(!await this.can(c,cid,perm,bid,sid))fail('FORBIDDEN',403);}
 private async company(c:PoolClient,id:string){const row=(await c.query('SELECT * FROM safeer.companies WHERE id=$1',[id])).rows[0];if(!row)fail('NOT_FOUND',404);return row;}
 private async audit(c:PoolClient,p:Principal,cid:string,action:string,target:string,bid:string|null=null,sid:string|null=null){await c.query('SET CONSTRAINTS ALL IMMEDIATE');if(!p.superAdministrator&&!await this.has(c,cid,'company.profile.read'))fail('SELF_ACCESS_CHANGE',409);await c.query('INSERT INTO safeer.company_audit(id,company_id,actor_id,action,target_id,branch_id,station_id) VALUES($1,$2,$3,$4,$5,$6,$7)',[randomUUID(),cid,p.id,action,target,bid,sid]);}
 async companies(token:string){return this.run(token,async(c,p)=>({items:(await c.query('SELECT id,slug,name_en AS "nameEn",name_ar AS "nameAr",status,version FROM safeer.companies ORDER BY name_en,id')).rows,canCreate:p.superAdministrator}));}
 async workspace(token:string,cid:string){uuid(cid);return this.run(token,async(c,p)=>{
  await this.company(c,cid);
  const company=(await c.query(`SELECT co.id,co.slug,co.name_en AS "nameEn",co.name_ar AS "nameAr",co.status,co.version,co.contact_email AS "contactEmail",co.phone,co.address,s.hold_minutes AS "holdMinutes",s.timezone,s.locale,s.country_code AS "countryCode",s.currency,
   ARRAY(SELECT a.country_code FROM safeer.company_country_access a WHERE a.company_id=co.id ORDER BY a.country_code) AS "operatingCountries" FROM safeer.companies co JOIN safeer.company_settings s ON s.company_id=co.id WHERE co.id=$1`,[cid])).rows[0];if(!company)fail('NOT_FOUND',404);
  const branches=(await c.query(`SELECT id,code,name_en AS "nameEn",name_ar AS "nameAr",active,version,safeer.company_can(company_id,'company.resources.manage',id) AS "canEdit" FROM safeer.branches WHERE company_id=$1 ORDER BY code`,[cid])).rows;
  const stations=(await c.query(`SELECT id,branch_id AS "branchId",code,name_en AS "nameEn",name_ar AS "nameAr",address,city_id AS "cityId",active,version,safeer.company_can(company_id,'company.resources.manage',branch_id,id) AS "canEdit" FROM safeer.stations WHERE company_id=$1 ORDER BY code`,[cid])).rows;
  const roles=await this.has(c,cid,'company.roles.read')?(await c.query(`SELECT r.id,r.code,r.display_name AS "displayName",r.scope,r.active,r.version,left(r.code,9)='personal_' AS personal,COALESCE(array_agg(p.permission_code ORDER BY p.permission_code) FILTER(WHERE p.permission_code IS NOT NULL),'{}') AS permissions FROM safeer.company_roles r LEFT JOIN safeer.company_role_permissions p ON (p.company_id,p.role_id)=(r.company_id,r.id) WHERE r.company_id=$1 GROUP BY r.id ORDER BY r.code`,[cid])).rows:[];
  const members=await this.has(c,cid,'company.members.read')?(await c.query(`SELECT m.id,m.user_id AS "userId",m.display_name AS "displayName",m.job_title AS "jobTitle",m.phone,u.normalized_login AS login,m.active,u.active AS "accountActive",m.version,safeer.member_visible(m.company_id,m.id,true) AS "canEdit",COALESCE((SELECT json_agg(json_build_object('roleId',a.role_id,'scope',a.scope,'branchId',a.branch_id,'stationId',a.station_id) ORDER BY a.id) FROM safeer.company_user_roles a WHERE (a.company_id,a.member_id)=(m.company_id,m.id)),'[]') AS assignments FROM safeer.company_users m JOIN safeer.users u ON u.id=m.user_id WHERE m.company_id=$1 ORDER BY m.display_name,m.id`,[cid])).rows:[];
  const audit=await this.has(c,cid,'company.audit.read')?(await c.query(`SELECT id,actor_id AS "actorId",action,target_id AS "targetId",occurred_at AS "occurredAt" FROM safeer.company_audit WHERE company_id=$1 ORDER BY occurred_at DESC,id LIMIT 100`,[cid])).rows:[];
  const grants=await this.can(c,cid,'company.members.manage')?(await c.query(`SELECT g.id,u.normalized_login AS login,g.reason,g.expires_at AS "expiresAt",g.revoked_at AS "revokedAt",g.expires_at>clock_timestamp() AND g.revoked_at IS NULL AS active,COALESCE((SELECT array_agg(permission_code ORDER BY permission_code) FROM safeer.support_access_grant_permissions p WHERE (p.company_id,p.grant_id)=(g.company_id,g.id)),'{}') AS permissions FROM safeer.support_access_grants g JOIN safeer.users u ON u.id=g.support_user_id WHERE g.company_id=$1 ORDER BY g.created_at DESC,g.id`,[cid])).rows:[];
  const managedBranches=[],memberBranches=[],memberStations=[];for(const b of branches){if(await this.can(c,cid,'company.resources.manage',b.id))managedBranches.push(b.id);if(await this.can(c,cid,'company.members.manage',b.id))memberBranches.push(b.id);}for(const st of stations)if(await this.can(c,cid,'company.members.manage',st.branchId,st.id))memberStations.push(st.id);
  await this.company(c,cid);
  const cities=(await c.query('SELECT id,code,name_en AS "nameEn",name_ar AS "nameAr",country_code AS "countryCode",active FROM safeer.cities ORDER BY name_en,id')).rows;
  // D82: the company's own colors and logo (logoVersion changes whenever the logo does, for cache-safe URLs).
  const branding=(await c.query('SELECT primary_color AS "primaryColor",secondary_color AS "secondaryColor",CASE WHEN logo IS NOT NULL THEN version END AS "logoVersion",version FROM safeer.company_branding WHERE company_id=$1',[cid])).rows[0]||null;
  return {company,branches,stations,cities,roles,members,audit,grants,branding,permissions:permissionCodes,capabilities:{billing:p.superAdministrator||await this.can(c,cid,'company.profile.manage'),financeRead:await this.has(c,cid,'company.finance.read'),superAdministrator:p.superAdministrator,profile:await this.can(c,cid,'company.profile.manage'),branchCreate:await this.can(c,cid,'company.resources.manage'),managedBranches,memberBranches,memberStations,memberCompanyScope:await this.can(c,cid,'company.members.manage'),membersRead:await this.has(c,cid,'company.members.read'),rolesRead:await this.has(c,cid,'company.roles.read'),auditRead:await this.has(c,cid,'company.audit.read'),supportRead:await this.can(c,cid,'company.members.manage'),memberCreate:await this.has(c,cid,'company.members.manage')&&await this.has(c,cid,'company.roles.read'),roleManage:await this.can(c,cid,'company.roles.manage'),routesRead:await this.can(c,cid,'company.routes.read'),routesManage:Boolean((await c.query('SELECT safeer.route_manage($1) AS ok',[cid])).rows[0].ok),fleetRead:await this.can(c,cid,'company.fleet.read'),driversRead:await this.can(c,cid,'company.drivers.read'),bookingsRead:await this.has(c,cid,'company.bookings.read'),ticketing:await this.has(c,cid,'company.ticketing.operate'),luggage:await this.has(c,cid,'company.luggage.operate'),luggageResolve:await this.has(c,cid,'company.luggage.resolve'),tripsManage:await this.has(c,cid,'company.trips.manage'),operations:await this.has(c,cid,'company.trips.read'),shipments:await this.has(c,cid,'company.shipments.operate'),shipmentsResolve:await this.has(c,cid,'company.shipments.resolve'),shipmentPrices:await this.has(c,cid,'company.shipments.prices'),stationScreen:await this.has(c,cid,'company.ticketing.operate')||await this.has(c,cid,'company.sessions.manage')||await this.has(c,cid,'company.resources.manage')||await this.can(c,cid,'company.profile.manage'),tripsRead:await this.can(c,cid,'company.trips.read'),supportManage:p.superAdministrator}};
 });}
 async create(token:string,input:unknown){
  const data=body(input,['nameEn','nameAr','slug','contactEmail','phone','address','holdMinutes','timezone','locale','countryCode','currency','operatingCountries','currentPassword']);
  const nameEn=text(data.nameEn),nameAr=text(data.nameAr),slug=text(data.slug,1,60).toLowerCase();if(!/^[a-z0-9]+(-[a-z0-9]+)*$/.test(slug))fail('INVALID_INPUT');
  const conf=settings(data),extra=operatingCountries(data.operatingCountries),email=data.contactEmail===undefined||data.contactEmail===''?'':login(data.contactEmail),phone=optional(data.phone,40),address=optional(data.address,300);
  await this.identity.reauthenticate(token,data.currentPassword);
  return this.run(token,async(c,p)=>{
   if(!p.superAdministrator)fail('FORBIDDEN',403);
   await knownZone(c,conf.timezone);
   const templates=(await c.query("SELECT * FROM safeer.roles WHERE scope IN ('company','branch','station') AND builtin AND active ORDER BY code")).rows;
   const template=templates.find(r=>r.code==='company_administrator');
   const adminPermissions=template?(await c.query('SELECT permission_code FROM safeer.role_permissions WHERE role_id=$1',[template.id])).rows.map(r=>r.permission_code):[];
   if(!['company.profile.read','company.members.read','company.members.manage','company.roles.read','company.roles.manage'].every(code=>adminPermissions.includes(code)))fail('COMPANY_ADMIN_TEMPLATE',409);
   const id=randomUUID();await c.query('INSERT INTO safeer.companies(id,slug,name_en,name_ar,contact_email,phone,address) VALUES($1,$2,$3,$4,$5,$6,$7)',[id,slug,nameEn,nameAr,email,phone,address]);
   const country=conf.countryCode??defaultCountry;await c.query('INSERT INTO safeer.company_settings(company_id,hold_minutes,timezone,locale,country_code,currency) VALUES($1,$2,$3,$4,$5,$6)',[id,conf.holdMinutes,conf.timezone,conf.locale,country,conf.currency??countries[country].currency]);
   if(extra?.length)await c.query('SELECT safeer.save_company_country_access($1,$2)',[id,extra]);
   let adminRole='';for(const r of templates){const rid=randomUUID();if(r.code==='company_administrator')adminRole=rid;await c.query('INSERT INTO safeer.company_roles(id,company_id,code,display_name,scope) VALUES($1,$2,$3,$4,$5)',[rid,id,r.code,r.display_name,r.scope]);await c.query("INSERT INTO safeer.company_role_permissions(company_id,role_id,permission_code) SELECT $1,$2,permission_code FROM safeer.role_permissions WHERE role_id=$3 AND permission_code LIKE 'company.%'",[id,rid,r.id]);}
   const member=randomUUID();await c.query('INSERT INTO safeer.company_users(id,company_id,user_id,display_name) VALUES($1,$2,$3,$4)',[member,id,p.id,p.displayName]);await c.query("INSERT INTO safeer.company_user_roles(id,company_id,member_id,role_id,scope) VALUES($1,$2,$3,$4,'company')",[randomUUID(),id,member,adminRole]);
   await this.audit(c,p,id,'company.created',id);return {id};
  },true);
 }
 async update(token:string,cid:string,input:unknown){
  uuid(cid);const data=body(input,['nameEn','nameAr','slug','status','contactEmail','phone','address','holdMinutes','timezone','locale','countryCode','currency','operatingCountries','version','currentPassword']);
  const nameEn=text(data.nameEn),nameAr=text(data.nameAr),conf=settings(data),extra=operatingCountries(data.operatingCountries),v=version(data.version),email=data.contactEmail===undefined||data.contactEmail===''?'':login(data.contactEmail),phone=optional(data.phone,40),address=optional(data.address,300);
  await this.identity.reauthenticate(token,data.currentPassword);
  return this.run(token,async(c,p)=>{
   const old=await this.company(c,cid);await this.need(c,cid,'company.profile.manage');await knownZone(c,conf.timezone);
   const previous=(await c.query(`SELECT country_code::text AS home,
    ARRAY(SELECT country_code FROM safeer.company_country_access WHERE company_id=$1 ORDER BY country_code) AS extra
    FROM safeer.company_settings WHERE company_id=$1`,[cid])).rows[0];
   const homeChanged=conf.countryCode!==undefined&&conf.countryCode!==previous.home;
   const countriesChanged=extra!==undefined&&JSON.stringify(extra)!==JSON.stringify(previous.extra);
   if(!p.superAdministrator&&(data.status!==undefined||data.slug!==undefined||homeChanged||countriesChanged))fail('FORBIDDEN',403);
   const status=data.status===undefined?old.status:text(data.status,1,20),slug=data.slug===undefined?old.slug:text(data.slug,1,60).toLowerCase();
   if(!['pending','approved','suspended','archived'].includes(status)||!/^[a-z0-9]+(-[a-z0-9]+)*$/.test(slug))fail('INVALID_INPUT');
   const result=await c.query('UPDATE safeer.companies SET name_en=$1,name_ar=$2,slug=$3,status=$4,contact_email=$5,phone=$6,address=$7,version=version+1 WHERE id=$8 AND version=$9 RETURNING id',[nameEn,nameAr,slug,status,email,phone,address,cid,v]);if(!result.rowCount)fail('STALE_VERSION',409);
   await c.query('UPDATE safeer.company_settings SET hold_minutes=$1,timezone=$2,locale=$3,country_code=COALESCE($5,country_code),currency=COALESCE($6,currency) WHERE company_id=$4',[conf.holdMinutes,conf.timezone,conf.locale,cid,conf.countryCode??null,conf.currency??null]);
   if(homeChanged||countriesChanged){
    // Old clients changing the home country did not submit the country grant list.
    const selected=extra??[...previous.extra,previous.home];
    await c.query('SELECT safeer.save_company_country_access($1,$2)',[cid,selected]);
    await this.audit(c,p,cid,'company.country_access_updated',cid);
   }
   await this.audit(c,p,cid,'company.updated',cid);return {id:cid};
  },true);
 }
 async resource(token:string,cid:string,kind:'branches'|'stations',id:string|undefined,input:unknown){
  uuid(cid);if(id)uuid(id);const data=body(input,['code','nameEn','nameAr','active','currentPassword',...(id?['version']:[]),...(kind==='stations'?['branchId','address','cityId']:[])]);
  const nameEn=text(data.nameEn),nameAr=text(data.nameAr),resourceCode=code(data.code),enabled=active(data.active),v=id?version(data.version):1;
  const cityId=data.cityId===undefined||data.cityId===null?null:uuid(data.cityId);
  const branchId=kind==='stations'?uuid(data.branchId):null,address=optional(data.address,300);await this.identity.reauthenticate(token,data.currentPassword);
  return this.run(token,async(c,p)=>{
   await this.company(c,cid);let bid=branchId;
   if(id){const old=(await c.query(`SELECT * FROM safeer.${kind} WHERE company_id=$1 AND id=$2`,[cid,id])).rows[0];if(!old)fail('NOT_FOUND',404);if(kind==='stations'&&old.branch_id!==branchId)fail('INVALID_RESOURCE_SCOPE');}
   if(kind==='branches')bid=id||null;
   await this.need(c,cid,'company.resources.manage',bid,kind==='stations'?id||null:null);
   if(branchId&&!(await c.query('SELECT 1 FROM safeer.branches WHERE company_id=$1 AND id=$2 AND (active OR $3::boolean)',[cid,branchId,Boolean(id)])).rowCount)fail('INVALID_RESOURCE_SCOPE');
   const rid=id||randomUUID();let result;
   if(kind==='branches')result=id?await c.query('UPDATE safeer.branches SET code=$1,name_en=$2,name_ar=$3,active=$4,version=version+1 WHERE company_id=$5 AND id=$6 AND version=$7 RETURNING id',[resourceCode,nameEn,nameAr,enabled,cid,id,v]):await c.query('INSERT INTO safeer.branches(id,company_id,code,name_en,name_ar,active) VALUES($1,$2,$3,$4,$5,$6) RETURNING id',[rid,cid,resourceCode,nameEn,nameAr,enabled]);
   else result=id?await c.query('UPDATE safeer.stations SET code=$1,name_en=$2,name_ar=$3,address=$4,active=$5,city_id=CASE WHEN $9::boolean THEN $10::uuid ELSE city_id END,version=version+1 WHERE company_id=$6 AND id=$7 AND version=$8 RETURNING id',[resourceCode,nameEn,nameAr,address,enabled,cid,id,v,data.cityId!==undefined,cityId]):await c.query('INSERT INTO safeer.stations(id,company_id,branch_id,code,name_en,name_ar,address,active,city_id) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9) RETURNING id',[rid,cid,branchId,resourceCode,nameEn,nameAr,address,enabled,cityId]);
   if(!result.rowCount)fail('STALE_VERSION',409);await this.audit(c,p,cid,kind==='branches'?'branch.saved':'station.saved',rid,kind==='branches'?rid:branchId,kind==='stations'?rid:null);return {id:rid};
  },true);
 }
 // Each assignment is a ready role ({roleId}) or, D73, custom permissions for this person ({permissions}).
 // own: this member's current personal roles, which only this member may keep.
 private async assignments(c:PoolClient,cid:string,value:unknown,own:Set<string>){
  if(!Array.isArray(value)||value.length>10)fail('INVALID_INPUT');const assignments:Assignment[]=[],unique=new Set();
  for(const input of value){const data=body(input,['roleId','branchId','stationId','permissions']),custom=data.permissions!==undefined;
   const bid=data.branchId===undefined||data.branchId===null?null:uuid(data.branchId),sid=data.stationId===undefined||data.stationId===null?null:uuid(data.stationId);
   let rid:string|null=null,scope='',perms:string[]=[];
   if(custom){
    // No branch means the whole company; a branch without a station means the whole branch.
    if(data.roleId!==undefined)fail('INVALID_INPUT');if(sid&&!bid)fail('INVALID_RESOURCE_SCOPE');
    perms=withProfile(permissions(data.permissions));if(!perms.length)fail('INVALID_PERMISSION');scope=sid?'station':bid?'branch':'company';
   }else{
    rid=uuid(data.roleId);const role=(await c.query('SELECT * FROM safeer.company_roles WHERE company_id=$1 AND id=$2 AND active',[cid,rid])).rows[0];
    if(!role||(personal(role.code)&&!own.has(rid)))fail('INVALID_ROLE_SCOPE');scope=role.scope;
    if((scope==='company'&&(bid||sid))||(scope==='branch'&&(!bid||sid))||(scope==='station'&&(!bid||!sid)))fail('INVALID_RESOURCE_SCOPE');
    perms=(await c.query('SELECT permission_code FROM safeer.company_role_permissions WHERE company_id=$1 AND role_id=$2',[cid,rid])).rows.map(r=>r.permission_code as string);
   }
   if(bid&&!(await c.query('SELECT 1 FROM safeer.branches WHERE company_id=$1 AND id=$2 AND active',[cid,bid])).rowCount)fail('INVALID_RESOURCE_SCOPE');
   if(sid&&!(await c.query('SELECT 1 FROM safeer.stations WHERE company_id=$1 AND branch_id=$2 AND id=$3 AND active',[cid,bid,sid])).rowCount)fail('INVALID_RESOURCE_SCOPE');
   await this.need(c,cid,'company.members.manage',bid,sid);
   // Writing a personal role needs company-wide role management and, as row-level security also requires,
   // every granted permission held company-wide.
   if(custom)await this.need(c,cid,'company.roles.manage');
   for(const perm of perms)if(!await this.can(c,cid,perm,custom?null:bid,custom?null:sid))fail('PRIVILEGE_ESCALATION',403);
   const key=[custom?'custom':rid,bid,sid].join(':');if(unique.has(key))fail('INVALID_INPUT');unique.add(key);
   assignments.push({roleId:rid,branchId:bid,stationId:sid,scope,permissions:custom?perms:null});
  }return assignments;
 }
 // D73: create or update the personal roles behind custom assignments, reusing this member's spare ones of the
 // same scope (a role's scope never changes), and switch off spares no longer used. Roles are never deleted;
 // an unused personal role grants nothing because only its own member may be assigned it.
 private async personalRoles(c:PoolClient,cid:string,own:{id:string;scope:string}[],assignments:Assignment[]){
  const kept=new Set(assignments.map(a=>a.roleId)),spare=own.filter(r=>!kept.has(r.id));
  for(const a of assignments){
   if(!a.permissions)continue;
   const i=spare.findIndex(r=>r.scope===a.scope),rid=i<0?randomUUID():spare.splice(i,1)[0].id;
   if(i<0)await c.query('INSERT INTO safeer.company_roles(id,company_id,code,display_name,scope) VALUES($1,$2,$3,$4,$5)',[rid,cid,'personal_'+rid.replaceAll('-',''),'Custom permissions',a.scope]);
   else await c.query('UPDATE safeer.company_roles SET active=true,version=version+1 WHERE company_id=$1 AND id=$2',[cid,rid]);
   await c.query('DELETE FROM safeer.company_role_permissions WHERE company_id=$1 AND role_id=$2',[cid,rid]);
   for(const perm of a.permissions)await c.query('INSERT INTO safeer.company_role_permissions(company_id,role_id,permission_code) VALUES($1,$2,$3)',[cid,rid,perm]);
   a.roleId=rid;
  }
  // A branch or station manager may remove someone's custom permissions without managing roles; the unused
  // role is then simply left unassigned.
  if(spare.length&&await this.can(c,cid,'company.roles.manage'))for(const r of spare){
   await c.query('DELETE FROM safeer.company_role_permissions WHERE company_id=$1 AND role_id=$2',[cid,r.id]);
   await c.query('UPDATE safeer.company_roles SET active=false,version=version+1 WHERE company_id=$1 AND id=$2',[cid,r.id]);
  }
 }
 async member(token:string,cid:string,id:string|undefined,input:unknown){
  uuid(cid);if(id)uuid(id);const data=body(input,id?['displayName','jobTitle','phone','active','assignments','version','currentPassword']:['displayName','jobTitle','phone','login','existing','assignments','currentPassword']);
  const jobTitle=data.jobTitle===undefined||data.jobTitle===null||String(data.jobTitle).trim()===''?null:text(data.jobTitle,1,80),phone=data.phone===undefined||data.phone===null||String(data.phone).trim()===''?null:mobileNumber(data.phone,'INVALID_PHONE');
  const displayName=text(data.displayName),enabled=id?active(data.active):true,v=id?version(data.version):1,email=id?'':login(data.login);
  if(!id&&typeof data.existing!=='boolean')fail('INVALID_INPUT');await this.identity.reauthenticate(token,data.currentPassword);
  await this.run(token,async(c)=>{await this.company(c,cid);if(!await this.has(c,cid,'company.members.manage'))fail('FORBIDDEN',403);});
  const temporaryPassword=!id&&!data.existing?secret().slice(0,24):null,encoded=temporaryPassword?await hashPassword(temporaryPassword):null;
  return this.run(token,async(c,p)=>{
   await this.company(c,cid);if(!await this.has(c,cid,'company.members.manage'))fail('FORBIDDEN',403);
   // D73: this member's own personal roles, the only ones they may keep.
   const own:{id:string;scope:string}[]=id?(await c.query(`SELECT DISTINCT r.id,r.scope FROM safeer.company_user_roles a JOIN safeer.company_roles r ON (r.company_id,r.id)=(a.company_id,a.role_id) WHERE a.company_id=$1 AND a.member_id=$2 AND left(r.code,9)='personal_'`,[cid,id])).rows:[];
   const assignments=await this.assignments(c,cid,data.assignments,new Set(own.map(r=>r.id)));if(enabled&&!assignments.length)fail('INVALID_ROLE_SCOPE');
   const mid=id||randomUUID();let uid='';
   if(id){const old=(await c.query('SELECT * FROM safeer.company_users WHERE company_id=$1 AND id=$2',[cid,id])).rows[0];if(!old)fail('NOT_FOUND',404);
    if(!(await c.query('SELECT safeer.member_visible($1,$2,true) AS ok',[cid,id])).rows[0].ok)fail('FORBIDDEN',403);
    await this.personalRoles(c,cid,own,assignments);
    uid=old.user_id;const result=await c.query('UPDATE safeer.company_users SET display_name=$1,active=$2,job_title=$6,phone=$7,version=version+1 WHERE company_id=$3 AND id=$4 AND version=$5 RETURNING id',[displayName,enabled,cid,id,v,jobTitle,phone]);if(!result.rowCount)fail('STALE_VERSION',409);
    await c.query('DELETE FROM safeer.company_user_roles WHERE company_id=$1 AND member_id=$2',[cid,id]);
   }else{
    await this.personalRoles(c,cid,own,assignments);
    if(data.existing){if(!p.superAdministrator)fail('FORBIDDEN',403);const u=(await c.query('SELECT id FROM safeer.users WHERE normalized_login=$1 AND active',[email])).rows[0];if(!u)fail('NOT_FOUND',404);uid=u.id;}
    else{uid=randomUUID();await c.query('INSERT INTO safeer.users(id,normalized_login,display_name,password_hash) VALUES($1,$2,$3,$4)',[uid,email,displayName,encoded]);}
    await c.query('INSERT INTO safeer.company_users(id,company_id,user_id,display_name,job_title,phone) VALUES($1,$2,$3,$4,$5,$6)',[mid,cid,uid,displayName,jobTitle,phone]);
   }
   for(const a of assignments)await c.query('INSERT INTO safeer.company_user_roles(id,company_id,member_id,role_id,scope,branch_id,station_id) VALUES($1,$2,$3,$4,$5,$6,$7)',[randomUUID(),cid,mid,a.roleId,a.scope,a.branchId,a.stationId]);
   const single=assignments.length===1?assignments[0]:null;await this.audit(c,p,cid,'member.saved',mid,single?.branchId||null,single?.stationId||null);
   return {id:mid,...(temporaryPassword?{user:{login:email},temporaryPassword}:{})};
  },true);
 }
 async role(token:string,cid:string,id:string|undefined,input:unknown){
  uuid(cid);if(id)uuid(id);const data=body(input,id?['displayName','active','permissions','version','currentPassword']:['displayName','scope','permissions','currentPassword']);
  const name=text(data.displayName),perms=withProfile(permissions(data.permissions)),enabled=id?active(data.active):true,v=id?version(data.version):1;
  const scope=id?'':text(data.scope,1,20);if(!id&&!['company','branch','station'].includes(scope))fail('INVALID_ROLE_SCOPE');await this.identity.reauthenticate(token,data.currentPassword);
  return this.run(token,async(c,p)=>{
   await this.company(c,cid);await this.need(c,cid,'company.roles.manage');for(const perm of perms)await this.need(c,cid,perm);
   // D73: a personal role changes only through its member's membership.
   if(id&&personal((await c.query('SELECT code FROM safeer.company_roles WHERE company_id=$1 AND id=$2',[cid,id])).rows[0]?.code))fail('INVALID_ROLE_SCOPE');
   const rid=id||randomUUID();if(id){const result=await c.query('UPDATE safeer.company_roles SET display_name=$1,active=$2,version=version+1 WHERE company_id=$3 AND id=$4 AND version=$5 RETURNING id',[name,enabled,cid,id,v]);if(!result.rowCount){const exists=(await c.query('SELECT id FROM safeer.company_roles WHERE company_id=$1 AND id=$2',[cid,id])).rowCount;fail(exists?'STALE_VERSION':'NOT_FOUND',exists?409:404);}}
   else await c.query('INSERT INTO safeer.company_roles(id,company_id,code,display_name,scope) VALUES($1,$2,$3,$4,$5)',[rid,cid,'custom_'+rid.replaceAll('-',''),name,scope]);
   await c.query('DELETE FROM safeer.company_role_permissions WHERE company_id=$1 AND role_id=$2',[cid,rid]);for(const perm of perms)await c.query('INSERT INTO safeer.company_role_permissions(company_id,role_id,permission_code) VALUES($1,$2,$3)',[cid,rid,perm]);
   await this.audit(c,p,cid,'company_role.saved',rid);return {id:rid};
  },true);
 }
 async support(token:string,cid:string,id:string|undefined,input:unknown){
  uuid(cid);if(id)uuid(id);const data=body(input,id?['currentPassword']:['login','reason','hours','permissions','currentPassword']);
  await this.identity.reauthenticate(token,data.currentPassword);
  return this.run(token,async(c,p)=>{
   if(!p.superAdministrator)fail('FORBIDDEN',403);await this.company(c,cid);
   const gid=id||randomUUID();if(id){const result=await c.query('UPDATE safeer.support_access_grants SET revoked_at=clock_timestamp() WHERE company_id=$1 AND id=$2 AND revoked_at IS NULL RETURNING id',[cid,id]);if(!result.rowCount)fail('NOT_FOUND',404);}
   else{
    const email=login(data.login),reason=text(data.reason,1,300),hours=data.hours,perms=permissions(data.permissions);
    if(typeof hours!=='number'||!Number.isSafeInteger(hours)||hours<1||hours>24||!perms.includes('company.profile.read')||perms.some(code=>!supportCodes.includes(code)))fail('INVALID_PERMISSION');
    const user=(await c.query("SELECT u.id FROM safeer.users u JOIN safeer.platform_user_roles a ON a.user_id=u.id JOIN safeer.roles r ON r.id=a.role_id WHERE u.normalized_login=$1 AND u.active AND r.code='platform_support_administrator' AND r.active",[email])).rows[0];if(!user)fail('INVALID_SUPPORT_USER');
    await c.query("WITH instant AS MATERIALIZED(SELECT clock_timestamp() AS now) INSERT INTO safeer.support_access_grants(id,company_id,support_user_id,approved_by,reason,created_at,expires_at) SELECT $1,$2,$3,$4,$5,now,now+$6*interval '1 hour' FROM instant",[gid,cid,user.id,p.id,reason,hours]);
    for(const perm of perms)await c.query('INSERT INTO safeer.support_access_grant_permissions(company_id,grant_id,permission_code) VALUES($1,$2,$3)',[cid,gid,perm]);
   }
   await this.audit(c,p,cid,id?'support.revoked':'support.granted',gid);return {id:gid};
  },true);
 }
}
