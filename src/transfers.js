import {moneyFormat} from './money.mjs';
import {intlLocale} from './locales/index.js';

const ar={
 'Receipt number':'رقم الإيصال',
 'Open full proof':'افتح الإثبات بالحجم الكامل',
 'Open PDF proof':'افتح إثبات الدفع PDF',
 'Transfer proof rejected':'رُفض إثبات التحويل',
 'Transfer proof received. Staff will check your payment.':'استُلم إثبات التحويل. سيتحقق الموظفون من الدفع.',
 'Transfer proof approved.':'تمت الموافقة على إثبات التحويل.',
 'Transfer proof rejected. You can send another file.':'رُفض إثبات التحويل. يمكنك إرسال ملف آخر.',
 'Transfer proof (PDF or image, up to 8 MB)':'إثبات التحويل (PDF أو صورة، حتى ٨ ميغابايت)',
 'Transfer payments':'مدفوعات التحويل','Payment review queue':'قائمة مراجعة التحويلات',
 'Receiving bank or service':'البنك أو خدمة التحويل','Account holder':'صاحب الحساب','Account number':'رقم الحساب',
 'Cash at the station':'الدفع نقداً في المحطة','Publish receiving instructions':'نشر تعليمات التحويل',
 'Replace or remove the QR when changing account details.':'استبدل رمز الدفع أو أزله عند تعديل بيانات الحساب.',
 'Payment QR image':'صورة رمز الدفع','Remove current QR':'إزالة رمز الدفع الحالي',
 'Transfer review access':'صلاحية مراجعة التحويلات','Grant access':'منح الصلاحية','Revoke access':'إلغاء الصلاحية',
 'No proofs awaiting review.':'لا توجد إثباتات بانتظار المراجعة.','Download proof':'تنزيل الإثبات',
 'Approve transfer':'الموافقة على التحويل','Reject transfer':'رفض التحويل','Reason shown to the customer':'السبب الذي يظهر للعميل',
 'Verify the credit, reference and destination in the bank records before approving. Approval requires an open station session.':'تحقق من المبلغ والمرجع ووجهة التحويل في سجل البنك قبل الموافقة. تتطلب الموافقة جلسة محطة مفتوحة.',
 'I verified the transfer in the bank records.':'تحققت من التحويل في سجلات البنك.',
 'The company changed its receiving instructions. Verify the saved destination.':'غيّرت الشركة تعليمات التحويل. تحقق من الحساب المسجل.',
 'Could not load transfer proofs.':'تعذر تحميل إثباتات التحويل.','Next page':'الصفحة التالية','Retry':'إعادة المحاولة',
 'Transfer reference':'مرجع التحويل','Bank transfer':'تحويل بنكي',
 'Choose the payment method offered by this company before the hold ends.':'اختر طريقة الدفع التي توفرها الشركة قبل انتهاء المهلة.',
 'Leave the bank fields empty to disable transfer instructions.':'اترك حقول البنك فارغة لتعطيل تعليمات التحويل.',
 'Choose a PNG, JPEG or WebP image up to 120 KB.':'اختر صورة PNG أو JPEG أو WebP بحجم لا يتجاوز ١٢٠ كيلوبايت.',
 'The receiving instructions changed. Reload before transferring. If you already sent money, contact the company.':'تغيّرت تعليمات التحويل. حدّث الحجز قبل التحويل. إذا أرسلت المبلغ بالفعل، تواصل مع الشركة.',
 'Enable bank transfer under Station payment settings to accept uploaded transfer proofs.':'فعّل التحويل البنكي في إعدادات مدفوعات المحطة لقبول الإثباتات.'
};
export const transferText=(lang,label)=>lang==='ar'?ar[label]||label:label;
export function transferDestination(d,language,e){
 if(!d?.bank)return '';
 const tr=label=>transferText(language,label);
 return `<dl>${[['Receiving bank or service',d.bank],['Account holder',d.holder],['Account number',d.account]].map(([label,value])=>`<div><dt>${tr(label)}</dt><dd><bdi>${e(value)}</bdi></dd></div>`).join('')}</dl>
 ${d.qr?`<img width="150" height="150" alt="${tr('Payment QR image')}" src="${e(d.qr)}">`:''}`;
}
export function transferView(data,{language,e}){
 const tr=label=>transferText(language,label),{settings,reviewer}=data.transfer;
 return `${settings?`<section class="staff-panel"><h2>${tr('Transfer payments')}</h2>
  <p>${tr('Enable bank transfer under Station payment settings to accept uploaded transfer proofs.')}</p>
  ${transferDestination(settings,language,e)}<button type="button" data-transfer-publish>${tr('Publish receiving instructions')}</button>
  <h3>${tr('Transfer review access')}</h3><div class="staff-grid">${data.members.filter(m=>m.active&&m.accountActive||settings.reviewers.includes(m.id)).map(m=>{
   const granted=settings.reviewers.includes(m.id);
   return `<article class="staff-record"><strong>${e(m.displayName)}</strong><p><bdi>${e(m.login)}</bdi></p>
    <button type="button" data-transfer-member="${e(m.id)}" data-grant="${!granted}">${tr(granted?'Revoke access':'Grant access')}</button></article>`;
  }).join('')}</div></section>`:''}
  ${reviewer?`<section class="staff-panel"><h2>${tr('Payment review queue')}</h2>
   <p>${tr('Verify the credit, reference and destination in the bank records before approving. Approval requires an open station session.')}</p>
   <div data-transfer-queue aria-live="polite"></div></section>`:''}`;
}
export function bindTransfer(root,data,ctx){
 const {api,openForm,currentPassword,language,e}=ctx,tr=label=>transferText(language,label);
 const base='companies/'+data.company.id,settings=data.transfer.settings;
 const publish=root.querySelector('[data-transfer-publish]');
 if(publish){
  const field=(name,label)=>`<label>${tr(label)}<input name="${name}" maxlength="100" value="${e(settings[name]||'')}"></label>`;
  publish.onclick=()=>openForm(tr('Publish receiving instructions'),`
   <label class="staff-check"><input name="cash" type="checkbox" ${settings.cash?'checked':''}>${tr('Cash at the station')}</label>
   <p>${tr('Leave the bank fields empty to disable transfer instructions.')}</p>
   ${field('bank','Receiving bank or service')}${field('holder','Account holder')}${field('account','Account number')}
   <label>${tr('Payment QR image')}<input type="file" name="qr" accept="image/png,image/jpeg,image/webp"></label>
   ${settings.hasQr?`<label class="staff-check"><input name="removeQr" type="checkbox">${tr('Remove current QR')}</label>`:''}${currentPassword()}`,async form=>{
    const file=form.get('qr');let qr=null;
    if(file.size){
     if(file.size>120000)throw Error(tr('Choose a PNG, JPEG or WebP image up to 120 KB.'));
     qr=await new Promise((resolve,reject)=>{const reader=new FileReader();reader.onload=()=>resolve(reader.result);reader.onerror=()=>reject(Error('INVALID_PROOF'));reader.readAsDataURL(file);});
    }
    try{return await api(base+'/transfer-settings','PUT',{revision:settings.revision,cash:form.has('cash'),bank:form.get('bank'),holder:form.get('holder'),account:form.get('account'),qr,keepQr:!qr&&!form.has('removeQr'),currentPassword:form.get('currentPassword')});}
    catch(error){if(error.message==='REPLACE_TRANSFER_QR')throw Error(tr('Replace or remove the QR when changing account details.'));throw error;}
   });
 }
 root.querySelectorAll('[data-transfer-member]').forEach(button=>button.onclick=()=>{
  const enabled=button.dataset.grant==='true',member=data.members.find(m=>m.id===button.dataset.transferMember);
  openForm(tr(enabled?'Grant access':'Revoke access'),`<p><bdi>${e(member.displayName)}</bdi></p>${currentPassword()}`,
   form=>api(base+'/transfer-reviewers/'+member.id,'PUT',{enabled,currentPassword:form.get('currentPassword')}));
 });
 const queue=root.querySelector('[data-transfer-queue]');
 if(!queue)return;
 const load=async after=>{
  try{
   const rows=await api(base+'/transfer-queue'+(after?'?after='+encodeURIComponent(after):''));
   const proofUrl=row=>'/api/v1/'+base+'/bookings/'+encodeURIComponent(row.id)+'/passenger-proof';
   queue.innerHTML=`<div class="staff-grid">${rows.map(row=>`<article class="staff-record">
    <h3><bdi>${e(row.reference)}</bdi></h3><p><bdi>${e(moneyFormat(row.amountMinor,row.currency,intlLocale(language)))}</bdi></p>
    <p>${tr('Transfer reference')} <bdi>${e(row.transferReference)}</bdi></p>${transferDestination(row,language,e)}
    ${row.destinationChanged?`<p role="status">${tr('The company changed its receiving instructions. Verify the saved destination.')}</p>`:''}
    ${['image/jpeg','image/png','image/webp'].includes(row.proofType)?`<a class="transfer-proof-preview" href="${e(proofUrl(row))}?preview=1" target="_blank" rel="noopener noreferrer">
      <img loading="lazy" width="240" height="150" alt="${tr('Open full proof')}" src="${e(proofUrl(row))}?preview=1">
    </a>`:''}
    <div class="staff-actions">
    ${row.proofType==='application/pdf'?`<a href="${e(proofUrl(row))}?preview=1" target="_blank" rel="noopener noreferrer">${tr('Open PDF proof')}</a>`:''}
    <a href="${e(proofUrl(row))}" download>${tr('Download proof')}</a>
    ${row.canApprove?`<button data-transfer-approve="${e(row.id)}" type="button">${tr('Approve transfer')}</button>`:''}
    <button data-transfer-reject="${e(row.id)}" type="button">${tr('Reject transfer')}</button></div></article>`).join('')||`<p>${tr('No proofs awaiting review.')}</p>`}</div>
    ${rows.length===50?`<button data-transfer-next type="button">${tr('Next page')}</button>`:''}`;
   const review=(id,approve)=>{
    const row=rows.find(item=>item.id===id);
    const fields=approve?`<label class="staff-check"><input type="checkbox" required>${tr('I verified the transfer in the bank records.')}</label>`:
     `<label>${tr('Reason shown to the customer')}<textarea name="reason" maxlength="300" required></textarea></label>`;
    openForm(tr(approve?'Approve transfer':'Reject transfer'),`<p><bdi>${e(row.reference)}</bdi></p>${fields}`,form=>
     api(base+'/bookings/'+row.id+'/passenger-proof','POST',{approve,submission:row.submission,...(!approve?{reason:form.get('reason')}:{})}));
   };
   queue.querySelectorAll('[data-transfer-approve]').forEach(button=>button.onclick=()=>review(button.dataset.transferApprove,true));
   queue.querySelectorAll('[data-transfer-reject]').forEach(button=>button.onclick=()=>review(button.dataset.transferReject,false));
   const next=queue.querySelector('[data-transfer-next]');if(next)next.onclick=()=>load(rows.at(-1).id);
  }catch{
   const proofUrl=row=>'/api/v1/'+base+'/bookings/'+encodeURIComponent(row.id)+'/passenger-proof';
   queue.innerHTML=`<p role="alert">${tr('Could not load transfer proofs.')}</p><button type="button">${tr('Retry')}</button>`;
   queue.querySelector('button').onclick=()=>load(after);
  }
 };
 void load();
}
