import { useEffect, useState, type FormEvent } from 'react'
import { supabase } from './lib/supabase'

type PortalSnapshot = {
  party: { display_name: string; party_type: string; phone: string | null }
  invoices: { invoice_no: number; invoice_at: string; invoice_kind: string; status: string; payment_status: string; subtotal_amount: number; labor_amount: number; amount_paid: number; balance_amount: number }[]
  consignments: { consignment_no: number; received_at: string; origin: string | null; initial_weight_kg: number; remaining_weight_kg: number; status: string }[]
  settlements: { settlement_no: number; amount: number; direction: string; paid_at: string; payment_method: string; reference_no: string | null }[]
  ledger: { entry_date: string; entry_no: number; description: string; debit: number; credit: number; running_balance: number }[]
}

const money = (value: number) => Number(value || 0).toLocaleString('fa-IR') + ' ریال'
const date = (value: string) => value ? new Intl.DateTimeFormat('fa-IR',{dateStyle:'medium',timeStyle:'short'}).format(new Date(value)) : '—'
const partyType = (value: string) => value === 'buyer' ? 'خریدار' : value === 'supplier' ? 'صاحب بار / تأمین‌کننده' : value

export default function CounterpartyPortal({ token }: { token: string }) {
  const [snapshot,setSnapshot] = useState<PortalSnapshot|null>(null)
  const [phone,setPhone] = useState('')
  const [loading,setLoading] = useState(true)
  const [saving,setSaving] = useState(false)
  const [error,setError] = useState('')
  const [notice,setNotice] = useState('')

  useEffect(()=>{
    let cancelled=false
    const load=async()=>{
      if(!supabase){setError('ارتباط با سامانه برقرار نیست.');setLoading(false);return}
      if(!token || token.length!==64){setError('لینک دسترسی معتبر نیست.');setLoading(false);return}
      const {data,error}=await supabase.rpc('get_counterparty_portal_snapshot',{p_token:token})
      if(cancelled)return
      if(error){setError('این لینک منقضی، لغو شده یا معتبر نیست.');setLoading(false);return}
      const value=data as PortalSnapshot
      setSnapshot(value)
      setPhone(value.party?.phone||'')
      setLoading(false)
    }
    void load()
    return ()=>{cancelled=true}
  },[token])

  const savePhone=async(e:FormEvent)=>{
    e.preventDefault()
    if(!supabase||!snapshot)return
    setSaving(true);setNotice('');setError('')
    const {data,error}=await supabase.rpc('update_counterparty_portal_phone',{p_token:token,p_phone:phone})
    setSaving(false)
    if(error){setError(error.message);return}
    setSnapshot({...snapshot,party:{...snapshot.party,phone:String(data||phone)}})
    setNotice('شماره تلفن با موفقیت به‌روزرسانی شد.')
  }

  return <div className="portal-shell" dir="rtl">
    <main className="portal-main">
      <header className="portal-header">
        <div className="brand-mark">ت</div>
        <div><h1>درگاه مشاهده حساب</h1><p>مشاهده سوابق مالی و بار؛ بدون نیاز به رمز عبور</p></div>
      </header>
      {loading&&<section className="panel portal-message">در حال بررسی لینک دسترسی…</section>}
      {!loading&&error&&<section className="panel portal-message"><h2>دسترسی ممکن نیست</h2><p>{error}</p><p className="form-hint">از صادرکننده لینک بخواهید وضعیت یا تاریخ انقضای آن را بررسی کند.</p></section>}
      {snapshot&&<>
        <section className="panel">
          <div className="panel-head"><div><h2>{snapshot.party.display_name}</h2><p>{partyType(snapshot.party.party_type)} · دسترسی فقط‌خواندنی</p></div><span className="tag good">لینک معتبر</span></div>
          <form onSubmit={savePhone} className="portal-phone-form">
            <label>شماره تلفن ثبت‌شده<input type="tel" inputMode="tel" required minLength={8} maxLength={16} value={phone} onChange={e=>setPhone(e.target.value)}/></label>
            <button className="primary" disabled={saving}>{saving?'در حال ذخیره…':'به‌روزرسانی شماره تلفن'}</button>
          </form>
          {notice&&<p className="portal-notice">{notice}</p>}
          {error&&<p className="portal-error">{error}</p>}
          <p className="form-hint">در این درگاه فقط شماره تلفن قابل تغییر است. فاکتورها، بارنامه‌ها، تسویه‌ها و گردش حساب صرفاً برای مشاهده نمایش داده می‌شوند.</p>
        </section>

        <section className="panel">
          <div className="panel-head"><div><h2>فاکتورهای خرید / فروش</h2><p>آخرین فاکتورهای ثبت‌شده به نام این شخص</p></div><b>{snapshot.invoices.length.toLocaleString('fa-IR')}</b></div>
          <div className="table-wrap"><table><thead><tr><th>شماره</th><th>تاریخ</th><th>نوع</th><th>وضعیت</th><th>مبلغ فاکتور</th><th>دریافتی</th><th>مانده</th></tr></thead><tbody>
            {snapshot.invoices.map((x,i)=><tr key={x.invoice_no+'-'+i}><td>#{x.invoice_no}</td><td>{date(x.invoice_at)}</td><td>{x.invoice_kind==='cash'?'نقدی':'نسیه'}</td><td>{x.payment_status}</td><td>{money(Number(x.subtotal_amount)+Number(x.labor_amount))}</td><td>{money(Number(x.amount_paid))}</td><td>{money(Number(x.balance_amount))}</td></tr>)}
          </tbody></table>{!snapshot.invoices.length&&<p className="portal-empty">فاکتوری برای نمایش وجود ندارد.</p>}</div>
        </section>

        <section className="panel">
          <div className="panel-head"><div><h2>بارنامه‌ها</h2><p>بارهای ثبت‌شده به نام این شخص</p></div><b>{snapshot.consignments.length.toLocaleString('fa-IR')}</b></div>
          <div className="table-wrap"><table><thead><tr><th>شماره</th><th>تاریخ ورود</th><th>مبدأ</th><th>وزن اولیه</th><th>مانده</th><th>وضعیت</th></tr></thead><tbody>
            {snapshot.consignments.map(x=><tr key={x.consignment_no}><td>#{x.consignment_no}</td><td>{date(x.received_at)}</td><td>{x.origin||'—'}</td><td>{Number(x.initial_weight_kg).toLocaleString('fa-IR')} کیلو</td><td>{Number(x.remaining_weight_kg).toLocaleString('fa-IR')} کیلو</td><td>{x.status}</td></tr>)}
          </tbody></table>{!snapshot.consignments.length&&<p className="portal-empty">بارنامه‌ای برای نمایش وجود ندارد.</p>}</div>
        </section>

        <section className="panel">
          <div className="panel-head"><div><h2>تسویه‌ها و پرداخت‌ها</h2><p>سوابق پرداخت و دریافت ثبت‌شده</p></div><b>{snapshot.settlements.length.toLocaleString('fa-IR')}</b></div>
          <div className="table-wrap"><table><thead><tr><th>شماره</th><th>تاریخ</th><th>نوع</th><th>روش</th><th>مبلغ</th><th>شناسه پیگیری</th></tr></thead><tbody>
            {snapshot.settlements.map(x=><tr key={x.settlement_no}><td>#{x.settlement_no}</td><td>{date(x.paid_at)}</td><td>{x.direction==='pay_to_party'?'پرداخت به شخص':'دریافت از شخص'}</td><td>{x.payment_method}</td><td>{money(Number(x.amount))}</td><td>{x.reference_no||'—'}</td></tr>)}
          </tbody></table>{!snapshot.settlements.length&&<p className="portal-empty">تسویه‌ای برای نمایش وجود ندارد.</p>}</div>
        </section>

        <section className="panel">
          <div className="panel-head"><div><h2>گردش حساب</h2><p>آخرین ردیف‌های ثبت‌شده در حساب این شخص</p></div><b>{snapshot.ledger.length.toLocaleString('fa-IR')}</b></div>
          <div className="table-wrap"><table><thead><tr><th>تاریخ</th><th>سند</th><th>شرح</th><th>بدهکار</th><th>بستانکار</th><th>مانده</th></tr></thead><tbody>
            {snapshot.ledger.map((x,i)=><tr key={x.entry_no+'-'+i}><td>{date(x.entry_date)}</td><td>#{x.entry_no}</td><td>{x.description}</td><td>{money(Number(x.debit))}</td><td>{money(Number(x.credit))}</td><td>{money(Number(x.running_balance))}</td></tr>)}
          </tbody></table>{!snapshot.ledger.length&&<p className="portal-empty">گردش حسابی برای نمایش وجود ندارد.</p>}</div>
        </section>
      </>}
      <footer className="portal-footer">این درگاه فقط اطلاعات ثبت‌شده را نمایش می‌دهد. برای اصلاح اطلاعات مالی یا پیگیری مغایرت، با حجره تماس بگیرید.</footer>
    </main>
  </div>
}
