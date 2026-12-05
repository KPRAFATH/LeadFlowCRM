(() => {
  'use strict';

  const MENU_META = {
    'Dashboard': { icon: '◫', key: 'dashboard' },
    'Leads': { icon: '👥', key: 'leads', badge: 'uncalledLeads', badgeClass: 'badge-orange' },
    'Prospects': { icon: '◷', key: 'prospects' },
    'Follow-ups': { icon: '◴', key: 'followUps', badge: 'dueFollowUps', badgeClass: 'badge-orange' },
    'Schedule Meeting': { icon: '📅', key: 'scheduleMeeting', badge: 'dueMeetings', badgeClass: 'badge-blue' },
    'Customers': { icon: '✓', key: 'clients' },
    'Sales': { icon: '🛍', key: 'sales' },
    'Invoices': { icon: '📄', key: 'invoices' },
    'Payments': { icon: '💳', key: 'payments', badge: 'overdueSales', badgeClass: 'badge-red' },
    'Expenses': { icon: '🧾', key: 'expenses' },
    'Chart of Accounts': { icon: '≣', key: 'chartOfAccounts' },
    'Reports': { icon: '📊', key: 'reports' }
  };

  const PROSPECT_STAGES = ['Document Receive', 'Overview Schedule', 'Meeting Schedule', 'Meeting Done'];
  const CALL_OUTCOMES = ['Connected', 'No Answer', 'Busy', 'Callback Requested', 'Not Interested', 'Wrong Number'];
  const PAYMENT_METHODS = ['Cash', 'Bank Transfer', 'UPI', 'Card', 'Other'];
  const ACCOUNT_TYPES = ['Asset', 'Liability', 'Equity', 'Income', 'Expense'];
  const INVOICE_STYLES = ['Classic', 'Modern', 'Minimal'];
  const INVOICE_ACCENTS = ['Navy', 'Slate', 'Emerald', 'Burgundy'];

  const state = {
    data: null,
    section: 'Dashboard',
    selectedLeadId: null,
    selectedSaleId: null,
    leadFilter: 'all',
    prospectStageFilter: 'all',
    followUpTab: 'overdue',
    meetingTab: 'overdue',
    salesFilter: 'all',
    accountTypeFilter: 'all',
    reportTab: 'overview',
    search: ''
  };

  const $ = (id) => document.getElementById(id);
  const csrfToken = () => document.querySelector('meta[name="lf-csrf"]')?.getAttribute('content') || '';

  function esc(v) {
    return String(v ?? '')
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  function aed(fils) {
    const num = Number(fils || 0) / 100;
    return 'AED ' + num.toLocaleString('en-AE', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  }

  function fmtDate(iso) {
    if (!iso) return '—';
    const d = new Date(iso);
    if (isNaN(d)) return '—';
    return d.toLocaleDateString('en-AE', { timeZone: 'Asia/Dubai', day: '2-digit', month: 'short', year: 'numeric' });
  }

  function fmtDateTime(iso) {
    if (!iso) return '—';
    const d = new Date(iso);
    if (isNaN(d)) return '—';
    return d.toLocaleString('en-AE', { timeZone: 'Asia/Dubai', day: '2-digit', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit' });
  }

  function toLocalInput(iso) {
    const d = iso ? new Date(iso) : new Date();
    if (isNaN(d)) return '';
    const pad = (n) => String(n).padStart(2, '0');
    return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`;
  }

  function toDateInput(iso) {
    const d = iso ? new Date(iso) : new Date();
    if (isNaN(d)) return '';
    const pad = (n) => String(n).padStart(2, '0');
    return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
  }

  function parseAEDToFils(val) {
    const cleaned = String(val ?? '').replace(/[^0-9.\-]/g, '');
    const num = parseFloat(cleaned);
    return isFinite(num) ? Math.round(num * 100) : 0;
  }

  function statusBadge(status) {
    const map = {
      'New / Uncalled': 'badge-blue',
      'No Answer': 'badge-orange',
      'Contacted': 'badge-teal',
      'Follow-up': 'badge-indigo',
      'Won': 'badge-green',
      'Lost': 'badge-gray',
      'Paid': 'badge-green',
      'Partially Paid': 'badge-orange',
      'Unpaid': 'badge-red',
      'Pending': 'badge-orange',
      'Completed': 'badge-green',
      'Cancelled': 'badge-gray',
      'Connected': 'badge-green',
      'Callback Requested': 'badge-blue',
      'Busy': 'badge-orange',
      'Not Interested': 'badge-gray',
      'Wrong Number': 'badge-red'
    };
    return `<span class="badge-pill ${map[status] || 'badge-gray'}">${esc(status)}</span>`;
  }

  let toastTimer = null;
  function showToast(msg, isError = false) {
    const el = $('toast');
    el.textContent = msg;
    el.classList.toggle('error', !!isError);
    el.classList.remove('hidden');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => el.classList.add('hidden'), 3200);
  }

  async function apiGet(url) {
    const res = await fetch(url, { credentials: 'same-origin' });
    if (res.status === 401) { location.reload(); return null; }
    const data = await res.json();
    if (!res.ok) {
      const msg = data.error || 'Request failed';
      showToast(msg, true);
      throw new Error(msg);
    }
    return data;
  }

  async function apiPost(url, payload) {
    const res = await fetch(url, {
      method: 'POST',
      credentials: 'same-origin',
      headers: {
        'Content-Type': 'application/json',
        'X-LF-CSRF': csrfToken()
      },
      body: JSON.stringify(payload || {})
    });
    if (res.status === 401) { location.reload(); return null; }
    const data = await res.json();
    if (!res.ok || data.ok === false) {
      const msg = data.error || 'Action failed';
      showToast(msg, true);
      throw new Error(msg);
    }
    return data;
  }

  window.addEventListener('unhandledrejection', (ev) => {
    ev.preventDefault();
  });

  async function refresh(toastMsg) {
    state.data = await apiGet('/api/bootstrap');
    if (!state.data) return;
    const accessible = state.data.user.accessibleSections || [];
    if (state.section !== 'Settings' && !accessible.includes(state.section)) {
      state.section = accessible[0] || 'Dashboard';
    }
    renderShell();
    renderMain();
    if (toastMsg) showToast(toastMsg);
  }

  function openModal(title, html, onBind) {
    $('modal-title').textContent = title;
    $('modal-body').innerHTML = html;
    $('modal-backdrop').classList.remove('hidden');
    if (onBind) onBind($('modal-body'));
  }

  function closeModal() {
    $('modal-backdrop').classList.add('hidden');
    $('modal-body').innerHTML = '';
  }

  function renderShell() {
    const d = state.data;
    const s = d.settings || {};
    $('company-name').textContent = (s.companyName || '').trim() || 'LeadFlow CRM';
    $('today-date').textContent = d.todayFormatted || '';
    $('user-badge').textContent = `${d.user.name} (${d.user.position || (d.user.isAdmin ? 'Admin' : 'Staff')})`;

    if (s.companyLogoBase64) {
      $('company-logo').src = 'data:image/png;base64,' + s.companyLogoBase64;
      $('company-logo-wrap').classList.remove('hidden');
    } else {
      $('company-logo-wrap').classList.add('hidden');
    }

    if (d.user.isAdmin) $('settings-btn').classList.remove('hidden');
    else $('settings-btn').classList.add('hidden');

    const nav = $('sidebar-nav');
    const counts = d.counts || {};
    nav.innerHTML = (d.user.accessibleSections || []).map((name) => {
      const meta = MENU_META[name] || { icon: '•' };
      const countVal = meta.badge ? (counts[meta.badge] || 0) : 0;
      const badgeHTML = countVal > 0 ? `<span class="badge-pill ${meta.badgeClass}">${countVal}</span>` : '';
      const active = state.section === name && !state.selectedLeadId && !state.selectedSaleId ? 'active' : '';
      return `<button class="nav-item ${active}" data-nav="${esc(name)}">
        <span class="nav-label"><span class="nav-ico">${meta.icon}</span><span>${esc(name)}</span></span>
        ${badgeHTML}
      </button>`;
    }).join('');
  }

  function setSection(name) {
    state.section = name;
    state.selectedLeadId = null;
    state.selectedSaleId = null;
    state.search = '';
    $('sidebar').classList.remove('open');
    renderShell();
    renderMain();
  }

  function openLeadDetail(leadId) {
    state.selectedLeadId = leadId;
    state.selectedSaleId = null;
    renderShell();
    renderMain();
  }

  function openSaleDetail(saleId) {
    state.selectedSaleId = saleId;
    state.selectedLeadId = null;
    renderShell();
    renderMain();
  }

  function renderMain() {
    if (state.selectedLeadId) {
      const lead = (state.data.leads || []).find((l) => l.id === state.selectedLeadId);
      if (lead) { renderLeadDetail(lead); return; }
      state.selectedLeadId = null;
    }
    if (state.selectedSaleId) {
      const sale = (state.data.sales || []).find((s) => s.id === state.selectedSaleId);
      if (sale) { renderSaleDetail(sale); return; }
      state.selectedSaleId = null;
    }

    $('page-title').textContent = state.section;
    const actions = $('topbar-actions');
    actions.innerHTML = '';

    switch (state.section) {
      case 'Dashboard': renderDashboard(actions); break;
      case 'Leads': renderLeads(actions); break;
      case 'Prospects': renderProspects(actions); break;
      case 'Follow-ups': renderFollowUps(actions, false); break;
      case 'Schedule Meeting': renderFollowUps(actions, true); break;
      case 'Customers': renderCustomers(actions); break;
      case 'Sales': renderSales(actions); break;
      case 'Invoices': renderInvoices(actions); break;
      case 'Payments': renderPayments(actions); break;
      case 'Expenses': renderExpenses(actions); break;
      case 'Chart of Accounts': renderAccounts(actions); break;
      case 'Reports': renderReports(actions); break;
      case 'Settings': renderSettings(actions); break;
      default: $('main-content').innerHTML = '<div class="empty-text">Section not available.</div>';
    }
  }

  // MARK: - Dashboard
  function renderDashboard(actions) {
    const d = state.data;
    const leads = d.leads || [];
    const followUps = d.followUps || [];
    const sales = d.sales || [];
    const payments = d.payments || [];
    const accessible = d.user.accessibleSections || [];

    const pool = leads.filter((l) => l.isInLeadsPool);
    const prospects = leads.filter((l) => l.isProspect);
    const clients = leads.filter((l) => l.isClient);
    const overdueFU = followUps.filter((f) => !f.isMeeting && f.isOverdue).sort((a, b) => new Date(a.dueDate) - new Date(b.dueDate));
    const todayFU = followUps.filter((f) => !f.isMeeting && f.isDueToday).sort((a, b) => new Date(a.dueDate) - new Date(b.dueDate));
    const upcomingFU = followUps.filter((f) => f.status === 'Pending' && f.isUpcoming).sort((a, b) => new Date(a.dueDate) - new Date(b.dueDate));
    const uncalled = pool.filter((l) => l.isNewLead);
    const dueSales = sales.filter((s) => s.isPaymentOverdue || s.isPaymentDueToday);
    const upcomingSales = sales.filter((s) => s.isPaymentDueSoon);

    const todayKey = toDateInput(d.serverNow);
    const salesToday = sales.filter((s) => toDateInput(s.saleDate) === todayKey);
    const paymentsToday = payments.filter((p) => toDateInput(p.paymentDate) === todayKey);
    const outstanding = sales.reduce((acc, s) => acc + (s.remainingBalancePaise || 0), 0);

    let kpis = [
      { title: 'Leads Pool', value: pool.length, sub: `${uncalled.length} new · ${pool.filter((l) => l.isNoAnswerLead).length} no answer`, nav: 'Leads' },
      { title: 'Prospects', value: prospects.length, sub: 'Documents, overview & meetings', nav: 'Prospects' },
      { title: 'Customers', value: clients.length, sub: 'Converted leads', nav: 'Customers' },
      { title: 'Follow-ups Due', value: overdueFU.length + todayFU.length, sub: `${overdueFU.length} overdue · ${todayFU.length} today`, nav: 'Follow-ups' }
    ];
    if (accessible.includes('Sales')) {
      kpis.push({ title: 'Sales Today', value: aed(salesToday.reduce((a, s) => a + s.totalAmountPaise, 0)), sub: `${salesToday.length} sales booked`, nav: 'Sales' });
    }
    if (accessible.includes('Payments')) {
      kpis.push({ title: 'Collected Today', value: aed(paymentsToday.reduce((a, p) => a + p.amountPaise, 0)), sub: `${paymentsToday.length} payments`, nav: 'Payments' });
      kpis.push({ title: 'Outstanding', value: aed(outstanding), sub: 'Remaining balance', nav: 'Payments' });
    }

    const rowList = (items, emptyMsg, renderRow) => items.length
      ? items.slice(0, 8).map(renderRow).join('')
      : `<div class="empty-text">${esc(emptyMsg)}</div>`;

    $('main-content').innerHTML = `
      <div class="kpi-grid">
        ${kpis.map((k) => `<div class="kpi-card" data-nav="${esc(k.nav)}">
          <div class="kpi-title">${esc(k.title)}</div>
          <div class="kpi-value">${esc(k.value)}</div>
          <div class="kpi-sub">${esc(k.sub)}</div>
        </div>`).join('')}
      </div>

      <div class="cards-2col">
        <section class="section-card">
          <div class="section-card-header">
            <div class="section-card-title">Overdue Follow-ups <span class="badge-pill badge-red">${overdueFU.length}</span></div>
            <button class="btn-link" data-nav="Follow-ups">View All</button>
          </div>
          <div class="section-card-body">
            ${rowList(overdueFU, 'No overdue follow-ups.', (f) => `
              <div class="list-row" data-open-lead="${esc(f.leadID)}">
                <div>
                  <div class="row-title">${esc(f.leadName)}</div>
                  <div class="row-sub" style="color:var(--red)">${esc(fmtDateTime(f.dueDate))}${f.notes ? ' — ' + esc(f.notes) : ''}</div>
                </div>
              </div>
            `)}
          </div>
        </section>

        <section class="section-card">
          <div class="section-card-header">
            <div class="section-card-title">Follow-ups Due Today <span class="badge-pill badge-orange">${todayFU.length}</span></div>
            <button class="btn-link" data-nav="Follow-ups">View All</button>
          </div>
          <div class="section-card-body">
            ${rowList(todayFU, 'No remaining follow-ups scheduled for today.', (f) => `
              <div class="list-row" data-open-lead="${esc(f.leadID)}">
                <div>
                  <div class="row-title">${esc(f.leadName)}</div>
                  <div class="row-sub">${esc(fmtDateTime(f.dueDate))}${f.leadPhone ? ' • ' + esc(f.leadPhone) : ''}${f.notes ? ' — ' + esc(f.notes) : ''}</div>
                </div>
              </div>
            `)}
          </div>
        </section>

        <section class="section-card">
          <div class="section-card-header">
            <div class="section-card-title">New / Uncalled Leads <span class="badge-pill badge-blue">${uncalled.length}</span></div>
            <button class="btn-link" data-nav="Leads">View All</button>
          </div>
          <div class="section-card-body">
            ${rowList(uncalled, 'All leads have been contacted.', (l) => `
              <div class="list-row" data-open-lead="${esc(l.id)}">
                <div>
                  <div class="row-title">${esc(l.name)}</div>
                  <div class="row-sub">${esc([l.phoneNumber, l.leadSource, l.productOrService].filter(Boolean).join(' • '))}</div>
                </div>
              </div>
            `)}
          </div>
        </section>

        <section class="section-card">
          <div class="section-card-header">
            <div class="section-card-title">Due & Overdue Payments <span class="badge-pill badge-red">${dueSales.length}</span></div>
            <button class="btn-link" data-nav="Payments">View All</button>
          </div>
          <div class="section-card-body">
            ${rowList(dueSales, 'No due or overdue payments.', (s) => `
              <div class="list-row" data-open-sale="${esc(s.id)}">
                <div>
                  <div class="row-title">${esc(s.leadName)} ${statusBadge(s.paymentStatus)}</div>
                  <div class="row-sub">Balance: ${esc(aed(s.remainingBalancePaise))} • Due: ${esc(fmtDate(s.nextPaymentDueDate || s.paymentDueDate))}</div>
                </div>
              </div>
            `)}
          </div>
        </section>
      </div>

      <section class="section-card">
        <div class="section-card-header">
          <div class="section-card-title">Upcoming Reminders (Next ${esc(d.settings.reminderWindowDays || 7)} Days) <span class="badge-pill badge-indigo">${upcomingFU.length + upcomingSales.length}</span></div>
        </div>
        <div class="section-card-body">
          ${(upcomingFU.length + upcomingSales.length) === 0 ? '<div class="empty-text">No upcoming reminders.</div>' : ''}
          ${upcomingFU.map((f) => `
            <div class="list-row" data-open-lead="${esc(f.leadID)}">
              <div>
                <div class="row-title"><span class="badge-pill badge-orange">${f.isMeeting ? 'Meeting' : 'Follow-up'}</span> ${esc(f.leadName)}</div>
                <div class="row-sub">${esc(fmtDateTime(f.dueDate))}${f.notes ? ' — ' + esc(f.notes) : ''}</div>
              </div>
            </div>
          `).join('')}
          ${upcomingSales.map((s) => `
            <div class="list-row" data-open-sale="${esc(s.id)}">
              <div>
                <div class="row-title"><span class="badge-pill badge-indigo">Payment Due</span> ${esc(s.leadName)}</div>
                <div class="row-sub">Due ${esc(fmtDate(s.nextPaymentDueDate))} • Balance: ${esc(aed(s.remainingBalancePaise))}</div>
              </div>
            </div>
          `).join('')}
        </div>
      </section>
    `;
  }

  // MARK: - Leads
  function renderLeads(actions) {
    const canUpload = !!state.data.user.canUploadLeads;
    const isAdmin = !!state.data.user.isAdmin;
    actions.innerHTML = `
      ${isAdmin ? `<button class="secondary" id="alloc-leads-btn">Allocate Leads</button>` : ''}
      ${canUpload ? `<button class="secondary" id="import-leads-btn">Import CSV</button>` : ''}
      <button class="primary" id="add-lead-btn">+ New Lead</button>
    `;
    $('add-lead-btn').onclick = () => showLeadModal();
    if ($('import-leads-btn')) $('import-leads-btn').onclick = () => showImportLeadsModal();
    if ($('alloc-leads-btn')) $('alloc-leads-btn').onclick = () => showLeadAllocationModal();

    const pool = (state.data.leads || []).filter((l) => l.isInLeadsPool);
    const q = state.search.toLowerCase();
    const filtered = pool.filter((l) => {
      if (state.leadFilter === 'new' && !l.isNewLead) return false;
      if (state.leadFilter === 'noAnswer' && !l.isNoAnswerLead) return false;
      if (state.leadFilter === 'scheduled' && !l.isScheduledNextTime) return false;
      if (q && ![l.name, l.phoneNumber, l.company, l.leadSource, l.productOrService].some((v) => (v || '').toLowerCase().includes(q))) return false;
      return true;
    });

    $('main-content').innerHTML = `
      <div class="toolbar">
        <div class="segmented">
          ${[
            ['all', `All (${pool.length})`],
            ['new', `New (${pool.filter((l) => l.isNewLead).length})`],
            ['noAnswer', `No Answer (${pool.filter((l) => l.isNoAnswerLead).length})`],
            ['scheduled', `Scheduled (${pool.filter((l) => l.isScheduledNextTime).length})`]
          ].map(([k, lbl]) => `<button class="seg-btn ${state.leadFilter === k ? 'active' : ''}" data-lead-filter="${k}">${esc(lbl)}</button>`).join('')}
        </div>
        <input class="search-input" id="view-search" placeholder="Search leads…" value="${esc(state.search)}">
      </div>
      <div class="table-wrap">
        <table>
          <thead>
            <tr>
              <th>Name</th>
              <th>Phone</th>
              <th>Company</th>
              <th>Source</th>
              <th>Product / Service</th>
              <th>Status</th>
              ${isAdmin ? '<th>Assigned To</th>' : ''}
              <th>No Answer</th>
              <th>Last Attempt</th>
            </tr>
          </thead>
          <tbody>
            ${filtered.length ? filtered.map((l) => `
              <tr class="clickable-row" data-open-lead="${esc(l.id)}">
                <td><strong>${esc(l.name)}</strong></td>
                <td>${esc(l.phoneNumber)}</td>
                <td>${esc(l.company || '—')}</td>
                <td>${esc(l.leadSource || '—')}</td>
                <td>${esc(l.productOrService || '—')}</td>
                <td>${statusBadge(l.status)}</td>
                ${isAdmin ? `<td>${esc(l.assignedUserName || 'Unassigned')}</td>` : ''}
                <td>${l.noAnswerCount || 0}</td>
                <td>${esc(fmtDateTime(l.lastNoAnswerAt || l.lastContactedAt))}</td>
              </tr>
            `).join('') : `<tr><td colspan="${isAdmin ? 9 : 8}" class="empty-text">No leads match this filter.</td></tr>`}
          </tbody>
        </table>
      </div>
    `;
    bindSearch();
  }

  // MARK: - Prospects
  function renderProspects(actions) {
    actions.innerHTML = `<button class="primary" id="add-lead-btn">+ New Lead</button>`;
    $('add-lead-btn').onclick = () => showLeadModal();

    const prospects = (state.data.leads || []).filter((l) => l.isProspect);
    const q = state.search.toLowerCase();
    const filtered = prospects.filter((l) => {
      if (state.prospectStageFilter !== 'all' && l.prospectStage !== state.prospectStageFilter) return false;
      if (q && ![l.name, l.phoneNumber, l.company, l.productOrService].some((v) => (v || '').toLowerCase().includes(q))) return false;
      return true;
    });

    $('main-content').innerHTML = `
      <div class="toolbar">
        <div class="segmented">
          <button class="seg-btn ${state.prospectStageFilter === 'all' ? 'active' : ''}" data-stage-filter="all">All (${prospects.length})</button>
          ${PROSPECT_STAGES.map((st) => `<button class="seg-btn ${state.prospectStageFilter === st ? 'active' : ''}" data-stage-filter="${esc(st)}">${esc(st)} (${prospects.filter((l) => l.prospectStage === st).length})</button>`).join('')}
        </div>
        <input class="search-input" id="view-search" placeholder="Search prospects…" value="${esc(state.search)}">
      </div>
      <div class="table-wrap">
        <table>
          <thead>
            <tr>
              <th>Name</th>
              <th>Phone</th>
              <th>Company</th>
              <th>Stage</th>
              <th>Documents</th>
              <th>Product / Service</th>
              <th>Actions</th>
            </tr>
          </thead>
          <tbody>
            ${filtered.length ? filtered.map((l) => `
              <tr class="clickable-row" data-open-lead="${esc(l.id)}">
                <td><strong>${esc(l.name)}</strong></td>
                <td>${esc(l.phoneNumber)}</td>
                <td>${esc(l.company || '—')}</td>
                <td><span class="badge-pill badge-teal">${esc(l.prospectStage)}</span></td>
                <td>${l.documentReceived ? '<span class="badge-pill badge-green">Received</span>' : '<span class="badge-pill badge-orange">Pending</span>'}</td>
                <td>${esc(l.productOrService || '—')}</td>
                <td>
                  <button class="btn btn-sm" data-prospect-step="${esc(l.id)}">Update Stage</button>
                  <button class="btn btn-sm" data-create-sale="${esc(l.id)}">Convert Sale</button>
                </td>
              </tr>
            `).join('') : `<tr><td colspan="7" class="empty-text">No prospects found.</td></tr>`}
          </tbody>
        </table>
      </div>
    `;
    bindSearch();
  }

  // MARK: - Follow-ups & Schedule Meeting
  function renderFollowUps(actions, isMeetingMode) {
    actions.innerHTML = `<button class="primary" id="new-fu-btn">+ ${isMeetingMode ? 'Schedule Meeting' : 'New Follow-up'}</button>`;
    $('new-fu-btn').onclick = () => showFollowUpModal(null, null, isMeetingMode);

    const all = (state.data.followUps || []).filter((f) => f.isMeeting === isMeetingMode);
    const activeTab = isMeetingMode ? state.meetingTab : state.followUpTab;
    const filtered = all.filter((f) => {
      if (activeTab === 'overdue') return f.isOverdue;
      if (activeTab === 'today') return f.isDueToday;
      if (activeTab === 'upcoming') return f.status === 'Pending' && f.isUpcoming;
      if (activeTab === 'pending') return f.status === 'Pending';
      if (activeTab === 'completed') return f.status === 'Completed';
      return true;
    });

    const attr = isMeetingMode ? 'data-meeting-tab' : 'data-fu-tab';
    $('main-content').innerHTML = `
      <div class="toolbar">
        <div class="segmented">
          ${[
            ['overdue', `Overdue (${all.filter((f) => f.isOverdue).length})`],
            ['today', `Today (${all.filter((f) => f.isDueToday).length})`],
            ['upcoming', `Upcoming (${all.filter((f) => f.status === 'Pending' && f.isUpcoming).length})`],
            ['pending', `All Pending (${all.filter((f) => f.status === 'Pending').length})`],
            ['completed', `Completed (${all.filter((f) => f.status === 'Completed').length})`]
          ].map(([k, lbl]) => `<button class="seg-btn ${activeTab === k ? 'active' : ''}" ${attr}="${k}">${esc(lbl)}</button>`).join('')}
        </div>
      </div>
      <div class="table-wrap">
        <table>
          <thead>
            <tr>
              <th>Lead</th>
              <th>Phone</th>
              <th>Due Date</th>
              <th>Notes</th>
              <th>Status</th>
              <th>Actions</th>
            </tr>
          </thead>
          <tbody>
            ${filtered.length ? filtered.map((f) => `
              <tr class="clickable-row" data-open-lead="${esc(f.leadID)}">
                <td><strong>${esc(f.leadName)}</strong></td>
                <td>${esc(f.leadPhone || '—')}</td>
                <td style="${f.isOverdue ? 'color:var(--red);font-weight:600' : ''}">${esc(fmtDateTime(f.dueDate))}</td>
                <td>${esc(f.notes || '—')}</td>
                <td>${statusBadge(f.status)}</td>
                <td>
                  ${f.status === 'Pending' ? `<button class="btn btn-sm" data-complete-fu="${esc(f.id)}">Complete</button>` : ''}
                  <button class="btn btn-sm" data-edit-fu="${esc(f.id)}">Edit</button>
                  <button class="danger btn-sm" data-del-fu="${esc(f.id)}">Delete</button>
                </td>
              </tr>
            `).join('') : `<tr><td colspan="6" class="empty-text">No ${isMeetingMode ? 'meetings' : 'follow-ups'} in this tab.</td></tr>`}
          </tbody>
        </table>
      </div>
    `;
  }

  // MARK: - Customers
  function renderCustomers(actions) {
    actions.innerHTML = `<button class="primary" id="new-sale-btn">+ New Sale</button>`;
    $('new-sale-btn').onclick = () => showCreateSaleModal(null);

    const clients = (state.data.leads || []).filter((l) => l.isClient);
    const q = state.search.toLowerCase();
    const filtered = clients.filter((l) => !q || [l.name, l.phoneNumber, l.company].some((v) => (v || '').toLowerCase().includes(q)));

    $('main-content').innerHTML = `
      <div class="toolbar">
        <div></div>
        <input class="search-input" id="view-search" placeholder="Search customers…" value="${esc(state.search)}">
      </div>
      <div class="table-wrap">
        <table>
          <thead>
            <tr>
              <th>Customer</th>
              <th>Phone</th>
              <th>Company</th>
              <th class="num">Total Sales</th>
              <th class="num">Paid</th>
              <th class="num">Balance</th>
            </tr>
          </thead>
          <tbody>
            ${filtered.length ? filtered.map((l) => `
              <tr class="clickable-row" data-open-lead="${esc(l.id)}">
                <td><strong>${esc(l.name)}</strong></td>
                <td>${esc(l.phoneNumber)}</td>
                <td>${esc(l.company || '—')}</td>
                <td class="num">${esc(aed(l.totalSalesPaise))}</td>
                <td class="num" style="color:var(--green)">${esc(aed(l.totalPaidPaise))}</td>
                <td class="num" style="${l.remainingBalancePaise > 0 ? 'color:var(--red);font-weight:600' : ''}">${esc(aed(l.remainingBalancePaise))}</td>
              </tr>
            `).join('') : `<tr><td colspan="6" class="empty-text">No customers found.</td></tr>`}
          </tbody>
        </table>
      </div>
    `;
    bindSearch();
  }

  // MARK: - Sales
  function renderSales(actions) {
    actions.innerHTML = `<button class="primary" id="new-sale-btn">+ New Sale</button>`;
    $('new-sale-btn').onclick = () => showCreateSaleModal(null);

    const sales = state.data.sales || [];
    const q = state.search.toLowerCase();
    const filtered = sales.filter((s) => {
      if (state.salesFilter === 'due' && !(s.isPaymentOverdue || s.isPaymentDueToday)) return false;
      if (state.salesFilter === 'unpaid' && s.paymentStatus !== 'Unpaid') return false;
      if (state.salesFilter === 'partial' && s.paymentStatus !== 'Partially Paid') return false;
      if (state.salesFilter === 'paid' && s.paymentStatus !== 'Paid') return false;
      if (q && ![s.leadName, s.invoiceNumber, s.notes].some((v) => (v || '').toLowerCase().includes(q))) return false;
      return true;
    });

    $('main-content').innerHTML = `
      <div class="toolbar">
        <div class="segmented">
          ${[
            ['all', `All (${sales.length})`],
            ['due', 'Due & Overdue'],
            ['unpaid', 'Unpaid'],
            ['partial', 'Partially Paid'],
            ['paid', 'Paid']
          ].map(([k, lbl]) => `<button class="seg-btn ${state.salesFilter === k ? 'active' : ''}" data-sales-filter="${k}">${esc(lbl)}</button>`).join('')}
        </div>
        <input class="search-input" id="view-search" placeholder="Search sales or invoice #…" value="${esc(state.search)}">
      </div>
      <div class="table-wrap">
        <table>
          <thead>
            <tr>
              <th>Date</th>
              <th>Customer</th>
              <th>Invoice #</th>
              <th class="num">Total</th>
              <th class="num">Paid</th>
              <th class="num">Balance</th>
              <th>Status</th>
              <th>Due Date</th>
            </tr>
          </thead>
          <tbody>
            ${filtered.length ? filtered.map((s) => `
              <tr class="clickable-row" data-open-sale="${esc(s.id)}">
                <td>${esc(fmtDate(s.saleDate))}</td>
                <td><strong>${esc(s.leadName)}</strong></td>
                <td>${esc(s.invoiceNumber || '—')}</td>
                <td class="num">${esc(aed(s.totalAmountPaise))}</td>
                <td class="num" style="color:var(--green)">${esc(aed(s.totalPaidPaise))}</td>
                <td class="num">${esc(aed(s.remainingBalancePaise))}</td>
                <td>${statusBadge(s.paymentStatus)}</td>
                <td style="${s.isPaymentOverdue ? 'color:var(--red);font-weight:600' : ''}">${esc(fmtDate(s.nextPaymentDueDate || s.paymentDueDate))}</td>
              </tr>
            `).join('') : `<tr><td colspan="8" class="empty-text">No sales found.</td></tr>`}
          </tbody>
        </table>
      </div>
    `;
    bindSearch();
  }

  // MARK: - Invoices
  function renderInvoices(actions) {
    const sales = state.data.sales || [];
    const q = state.search.toLowerCase();
    const filtered = sales.filter((s) => !q || [s.leadName, s.invoiceNumber].some((v) => (v || '').toLowerCase().includes(q)));

    $('main-content').innerHTML = `
      <div class="toolbar">
        <div></div>
        <input class="search-input" id="view-search" placeholder="Search invoices…" value="${esc(state.search)}">
      </div>
      <div class="table-wrap">
        <table>
          <thead>
            <tr>
              <th>Invoice #</th>
              <th>Customer</th>
              <th>Date</th>
              <th class="num">Total</th>
              <th class="num">Balance</th>
              <th>Status</th>
              <th>PDF</th>
            </tr>
          </thead>
          <tbody>
            ${filtered.length ? filtered.map((s) => `
              <tr class="clickable-row" data-open-sale="${esc(s.id)}">
                <td><strong>${esc(s.invoiceNumber || 'Draft')}</strong></td>
                <td>${esc(s.leadName)}</td>
                <td>${esc(fmtDate(s.saleDate))}</td>
                <td class="num">${esc(aed(s.totalAmountPaise))}</td>
                <td class="num">${esc(aed(s.remainingBalancePaise))}</td>
                <td>${statusBadge(s.paymentStatus)}</td>
                <td>
                  ${s.invoiceGenerated
                    ? `<a class="btn btn-sm" href="/invoice/${esc(s.id)}" target="_blank">Download PDF</a>`
                    : `<button class="btn btn-sm" data-gen-invoice="${esc(s.id)}">Generate Invoice</button>`}
                </td>
              </tr>
            `).join('') : `<tr><td colspan="7" class="empty-text">No invoices found.</td></tr>`}
          </tbody>
        </table>
      </div>
    `;
    bindSearch();
  }

  // MARK: - Payments
  function renderPayments(actions) {
    const sales = state.data.sales || [];
    const payments = state.data.payments || [];
    const dueSales = sales.filter((s) => s.remainingBalancePaise > 0);
    const totalCollected = payments.reduce((a, p) => a + p.amountPaise, 0);
    const totalOutstanding = dueSales.reduce((a, s) => a + s.remainingBalancePaise, 0);

    $('main-content').innerHTML = `
      <div class="kpi-grid">
        <div class="kpi-card"><div class="kpi-title">Total Collected</div><div class="kpi-value" style="color:var(--green)">${esc(aed(totalCollected))}</div><div class="kpi-sub">${payments.length} payments</div></div>
        <div class="kpi-card"><div class="kpi-title">Outstanding Receivables</div><div class="kpi-value" style="color:var(--red)">${esc(aed(totalOutstanding))}</div><div class="kpi-sub">${dueSales.length} open sales</div></div>
      </div>

      <section class="section-card">
        <div class="section-card-header"><div class="section-card-title">Open Balances</div></div>
        <div class="section-card-body">
          ${dueSales.length ? dueSales.map((s) => `
            <div class="list-row" data-open-sale="${esc(s.id)}">
              <div>
                <div class="row-title">${esc(s.leadName)} ${s.invoiceNumber ? '(' + esc(s.invoiceNumber) + ')' : ''}</div>
                <div class="row-sub">Balance: ${esc(aed(s.remainingBalancePaise))} • Due: ${esc(fmtDate(s.nextPaymentDueDate || s.paymentDueDate))}</div>
              </div>
              <button class="primary btn-sm" data-record-payment="${esc(s.id)}">Record Payment</button>
            </div>
          `).join('') : '<div class="empty-text">All sales are fully paid.</div>'}
        </div>
      </section>

      <div class="table-wrap">
        <table>
          <thead>
            <tr>
              <th>Date</th>
              <th>Customer</th>
              <th>Invoice #</th>
              <th>Method</th>
              <th>Reference</th>
              <th class="num">Amount</th>
              <th>Actions</th>
            </tr>
          </thead>
          <tbody>
            ${payments.length ? payments.map((p) => `
              <tr>
                <td>${esc(fmtDate(p.paymentDate))}</td>
                <td><strong>${esc(p.leadName)}</strong></td>
                <td>${esc(p.invoiceNumber || '—')}</td>
                <td>${esc(p.method)}</td>
                <td>${esc(p.referenceNumber || '—')}</td>
                <td class="num" style="color:var(--green);font-weight:600">${esc(aed(p.amountPaise))}</td>
                <td><button class="danger btn-sm" data-del-payment="${esc(p.id)}">Delete</button></td>
              </tr>
            `).join('') : `<tr><td colspan="7" class="empty-text">No payments recorded yet.</td></tr>`}
          </tbody>
        </table>
      </div>
    `;
  }

  // MARK: - Expenses
  function renderExpenses(actions) {
    actions.innerHTML = `<button class="primary" id="add-exp-btn">+ Add Expense</button>`;
    $('add-exp-btn').onclick = () => showExpenseModal(null);

    const expenses = state.data.expenses || [];
    const total = expenses.reduce((a, e) => a + e.amountFils, 0);
    const paid = expenses.reduce((a, e) => a + e.paidAmountFils, 0);
    const bal = expenses.reduce((a, e) => a + e.balanceFils, 0);

    $('main-content').innerHTML = `
      <div class="kpi-grid">
        <div class="kpi-card"><div class="kpi-title">Total Expenses</div><div class="kpi-value">${esc(aed(total))}</div><div class="kpi-sub">${expenses.length} entries</div></div>
        <div class="kpi-card"><div class="kpi-title">Paid</div><div class="kpi-value" style="color:var(--green)">${esc(aed(paid))}</div></div>
        <div class="kpi-card"><div class="kpi-title">Payable Balance</div><div class="kpi-value" style="color:var(--orange)">${esc(aed(bal))}</div></div>
      </div>
      <div class="table-wrap">
        <table>
          <thead>
            <tr>
              <th>Date</th>
              <th>Category</th>
              <th>Account</th>
              <th>Vendor</th>
              <th>Method</th>
              <th class="num">Amount</th>
              <th class="num">Balance</th>
              <th>Actions</th>
            </tr>
          </thead>
          <tbody>
            ${expenses.length ? expenses.map((e) => `
              <tr>
                <td>${esc(fmtDate(e.date))}</td>
                <td><strong>${esc(e.category)}</strong></td>
                <td>${esc(e.accountCode)}</td>
                <td>${esc(e.vendor || '—')}</td>
                <td>${esc(e.paymentMethod)}</td>
                <td class="num">${esc(aed(e.amountFils))}</td>
                <td class="num">${esc(aed(e.balanceFils))}</td>
                <td>
                  <button class="btn btn-sm" data-edit-exp="${esc(e.id)}">Edit</button>
                  <button class="danger btn-sm" data-del-exp="${esc(e.id)}">Delete</button>
                </td>
              </tr>
            `).join('') : `<tr><td colspan="8" class="empty-text">No expenses recorded yet.</td></tr>`}
          </tbody>
        </table>
      </div>
    `;
  }

  // MARK: - Chart of Accounts
  function renderAccounts(actions) {
    actions.innerHTML = `<button class="primary" id="add-acc-btn">+ Add Account</button>`;
    $('add-acc-btn').onclick = () => showAccountModal(null);

    const accounts = state.data.accounts || [];
    const filtered = accounts.filter((a) => state.accountTypeFilter === 'all' || a.type === state.accountTypeFilter);

    $('main-content').innerHTML = `
      <div class="toolbar">
        <div class="segmented">
          <button class="seg-btn ${state.accountTypeFilter === 'all' ? 'active' : ''}" data-acc-filter="all">All (${accounts.length})</button>
          ${ACCOUNT_TYPES.map((t) => `<button class="seg-btn ${state.accountTypeFilter === t ? 'active' : ''}" data-acc-filter="${esc(t)}">${esc(t)}</button>`).join('')}
        </div>
      </div>
      <div class="table-wrap">
        <table>
          <thead>
            <tr>
              <th>Code</th>
              <th>Account Name</th>
              <th>Type</th>
              <th>Sub-Type</th>
              <th class="num">Opening Balance</th>
              <th>Status</th>
              <th>Actions</th>
            </tr>
          </thead>
          <tbody>
            ${filtered.length ? filtered.map((a) => `
              <tr>
                <td><strong>${esc(a.code)}</strong></td>
                <td>${esc(a.name)}</td>
                <td><span class="badge-pill badge-indigo">${esc(a.type)}</span></td>
                <td>${esc(a.subType || '—')}</td>
                <td class="num">${esc(aed(a.openingBalanceFils))}</td>
                <td>${a.isActive ? '<span class="badge-pill badge-green">Active</span>' : '<span class="badge-pill badge-gray">Inactive</span>'}</td>
                <td>
                  <button class="btn btn-sm" data-edit-acc="${esc(a.id)}">Edit</button>
                  <button class="danger btn-sm" data-del-acc="${esc(a.id)}">Delete</button>
                </td>
              </tr>
            `).join('') : `<tr><td colspan="7" class="empty-text">No accounts found.</td></tr>`}
          </tbody>
        </table>
      </div>
    `;
  }

  // MARK: - Reports
  function renderReports(actions) {
    const d = state.data;
    const leads = d.leads || [];
    const sales = d.sales || [];
    const payments = d.payments || [];
    const expenses = d.expenses || [];
    const calls = d.callLogs || [];

    const totalSales = sales.reduce((a, s) => a + s.totalAmountPaise, 0);
    const totalCollected = payments.reduce((a, p) => a + p.amountPaise, 0);
    const totalExpenses = expenses.reduce((a, e) => a + e.amountFils, 0);
    const lostLeads = leads.filter((l) => l.status === 'Lost');

    let bodyHTML = '';
    if (state.reportTab === 'overview') {
      bodyHTML = `
        <div class="kpi-grid">
          <div class="kpi-card"><div class="kpi-title">Total Leads</div><div class="kpi-value">${leads.length}</div></div>
          <div class="kpi-card"><div class="kpi-title">Calls Logged</div><div class="kpi-value">${calls.length}</div></div>
          <div class="kpi-card"><div class="kpi-title">Total Revenue</div><div class="kpi-value">${esc(aed(totalSales))}</div></div>
          <div class="kpi-card"><div class="kpi-title">Total Collected</div><div class="kpi-value" style="color:var(--green)">${esc(aed(totalCollected))}</div></div>
          <div class="kpi-card"><div class="kpi-title">Total Expenses</div><div class="kpi-value" style="color:var(--orange)">${esc(aed(totalExpenses))}</div></div>
          <div class="kpi-card"><div class="kpi-title">Net Cash Flow</div><div class="kpi-value">${esc(aed(totalCollected - totalExpenses))}</div></div>
        </div>
      `;
    } else if (state.reportTab === 'accounts') {
      bodyHTML = `
        <div class="table-wrap">
          <table>
            <thead><tr><th>Category</th><th>Account Code</th><th class="num">Entries</th><th class="num">Total</th></tr></thead>
            <tbody>
              ${expenses.length ? expenses.map((e) => `<tr><td>${esc(e.category)}</td><td>${esc(e.accountCode)}</td><td class="num">1</td><td class="num">${esc(aed(e.amountFils))}</td></tr>`).join('') : '<tr><td colspan="4" class="empty-text">No expense records.</td></tr>'}
            </tbody>
          </table>
        </div>
      `;
    } else {
      bodyHTML = `
        <div class="table-wrap">
          <table>
            <thead><tr><th>Name</th><th>Phone</th><th>Lost Reason</th><th>Lost Date</th><th>Action</th></tr></thead>
            <tbody>
              ${lostLeads.length ? lostLeads.map((l) => `
                <tr>
                  <td><strong>${esc(l.name)}</strong></td>
                  <td>${esc(l.phoneNumber)}</td>
                  <td>${esc(l.lostReason || '—')}</td>
                  <td>${esc(fmtDate(l.lostAt))}</td>
                  <td><button class="btn btn-sm" data-restore-lead="${esc(l.id)}">Restore Lead</button></td>
                </tr>
              `).join('') : '<tr><td colspan="5" class="empty-text">No lost leads.</td></tr>'}
            </tbody>
          </table>
        </div>
      `;
    }

    $('main-content').innerHTML = `
      <div class="toolbar">
        <div class="segmented">
          <button class="seg-btn ${state.reportTab === 'overview' ? 'active' : ''}" data-report-tab="overview">Overview & Revenue</button>
          <button class="seg-btn ${state.reportTab === 'accounts' ? 'active' : ''}" data-report-tab="accounts">Accounts & Expenses</button>
          <button class="seg-btn ${state.reportTab === 'leads' ? 'active' : ''}" data-report-tab="leads">Leads & Lost Report (${lostLeads.length})</button>
        </div>
      </div>
      ${bodyHTML}
    `;
  }

  // MARK: - Lead Detail View
  function renderLeadDetail(lead) {
    $('page-title').textContent = lead.name;
    $('topbar-actions').innerHTML = `
      <button class="secondary" id="back-btn">← Back</button>
      <button class="secondary" id="edit-lead-btn">Edit</button>
      <button class="secondary" id="log-call-btn">Log Call</button>
      <button class="secondary" id="add-fu-btn">Follow-up</button>
      <button class="secondary" id="no-ans-btn">No Answer</button>
      ${!lead.isClient ? `<button class="primary" id="move-prospect-btn">Prospect</button>` : ''}
      <button class="primary" id="new-sale-lead-btn">Create Sale</button>
      ${lead.status !== 'Lost' ? `<button class="danger" id="mark-lost-btn">Lost</button>` : `<button class="secondary" data-restore-lead="${esc(lead.id)}">Restore</button>`}
    `;
    $('back-btn').onclick = () => { state.selectedLeadId = null; renderShell(); renderMain(); };
    $('edit-lead-btn').onclick = () => showLeadModal(lead);
    $('log-call-btn').onclick = () => showLogCallModal(lead);
    $('add-fu-btn').onclick = () => showFollowUpModal(lead, null, false);
    $('no-ans-btn').onclick = () => showNoAnswerModal(lead);
    if ($('move-prospect-btn')) $('move-prospect-btn').onclick = () => showMoveToProspectModal(lead);
    $('new-sale-lead-btn').onclick = () => showCreateSaleModal(lead);
    if ($('mark-lost-btn')) $('mark-lost-btn').onclick = () => showMarkLostModal(lead);

    const calls = (state.data.callLogs || []).filter((c) => c.leadID === lead.id);
    const fus = (state.data.followUps || []).filter((f) => f.leadID === lead.id);
    const sales = (state.data.sales || []).filter((s) => s.leadID === lead.id);

    $('main-content').innerHTML = `
      <section class="section-card">
        <div class="section-card-header">
          <div class="section-card-title">Lead Profile ${statusBadge(lead.status)} ${lead.isProspect ? `<span class="badge-pill badge-teal">${esc(lead.prospectStage)}</span>` : ''}</div>
          <button class="danger btn-sm" id="delete-lead-btn">Delete Lead</button>
        </div>
        <div class="detail-grid">
          <div><div class="kv-label">Phone</div><div class="kv-val">${esc(lead.phoneNumber)}</div></div>
          <div><div class="kv-label">Email</div><div class="kv-val">${esc(lead.email || '—')}</div></div>
          <div><div class="kv-label">Company</div><div class="kv-val">${esc(lead.company || '—')}</div></div>
          <div><div class="kv-label">Job / Role</div><div class="kv-val">${esc(lead.job || '—')}</div></div>
          <div><div class="kv-label">Nationality</div><div class="kv-val">${esc(lead.nationality || '—')}</div></div>
          <div><div class="kv-label">Salary</div><div class="kv-val">${lead.salaryFils ? esc(aed(lead.salaryFils)) : '—'}</div></div>
          <div><div class="kv-label">Source</div><div class="kv-val">${esc(lead.leadSource || '—')}</div></div>
          <div><div class="kv-label">Product / Service</div><div class="kv-val">${esc(lead.productOrService || '—')}</div></div>
          <div><div class="kv-label">Assigned To</div><div class="kv-val">${esc(lead.assignedUserName || 'Unassigned')}</div></div>
          <div style="grid-column:1/-1"><div class="kv-label">Notes</div><div class="kv-val">${esc(lead.notes || '—')}</div></div>
        </div>
      </section>

      <div class="cards-2col">
        <section class="section-card">
          <div class="section-card-header"><div class="section-card-title">Follow-ups & Meetings (${fus.length})</div></div>
          <div class="section-card-body">
            ${fus.length ? fus.map((f) => `
              <div class="list-row">
                <div>
                  <div class="row-title">${f.isMeeting ? '<span class="badge-pill badge-blue">Meeting</span> ' : ''}${esc(fmtDateTime(f.dueDate))} ${statusBadge(f.status)}</div>
                  <div class="row-sub">${esc(f.notes || '—')}</div>
                </div>
                ${f.status === 'Pending' ? `<button class="btn btn-sm" data-complete-fu="${esc(f.id)}">Complete</button>` : ''}
              </div>
            `).join('') : '<div class="empty-text">No follow-ups or meetings.</div>'}
          </div>
        </section>

        <section class="section-card">
          <div class="section-card-header"><div class="section-card-title">Call History (${calls.length})</div></div>
          <div class="section-card-body">
            ${calls.length ? calls.map((c) => `
              <div class="list-row">
                <div>
                  <div class="row-title">${statusBadge(c.outcome)} <span style="font-weight:400;color:var(--text-secondary)">${esc(fmtDateTime(c.callDate))}</span></div>
                  <div class="row-sub">${esc(c.notes || '—')}</div>
                </div>
              </div>
            `).join('') : '<div class="empty-text">No calls logged yet.</div>'}
          </div>
        </section>
      </div>

      <section class="section-card">
        <div class="section-card-header"><div class="section-card-title">Sales & Invoices (${sales.length})</div></div>
        <div class="section-card-body">
          ${sales.length ? sales.map((s) => `
            <div class="list-row" data-open-sale="${esc(s.id)}">
              <div>
                <div class="row-title">${esc(s.invoiceNumber || 'Sale')} — ${esc(aed(s.totalAmountPaise))} ${statusBadge(s.paymentStatus)}</div>
                <div class="row-sub">Paid: ${esc(aed(s.totalPaidPaise))} • Balance: ${esc(aed(s.remainingBalancePaise))}</div>
              </div>
            </div>
          `).join('') : '<div class="empty-text">No sales for this contact yet.</div>'}
        </div>
      </section>
    `;

    $('delete-lead-btn').onclick = async () => {
      if (!confirm(`Delete ${lead.name}?`)) return;
      await apiPost('/api/leads/delete', { id: lead.id });
      state.selectedLeadId = null;
      await refresh('Lead deleted.');
    };
  }

  // MARK: - Sale Detail View
  function renderSaleDetail(sale) {
    $('page-title').textContent = sale.invoiceNumber ? `Sale • ${sale.invoiceNumber}` : `Sale • ${sale.leadName}`;
    $('topbar-actions').innerHTML = `
      <button class="secondary" id="back-sale-btn">← Back</button>
      ${sale.remainingBalancePaise > 0 ? `<button class="primary" data-record-payment="${esc(sale.id)}">Record Payment</button>` : ''}
      ${sale.invoiceGenerated
        ? `<a class="btn" href="/invoice/${esc(sale.id)}" target="_blank">Download Invoice PDF</a>`
        : `<button class="secondary" data-gen-invoice="${esc(sale.id)}">Generate Invoice</button>`}
    `;
    $('back-sale-btn').onclick = () => { state.selectedSaleId = null; renderShell(); renderMain(); };

    const payments = (state.data.payments || []).filter((p) => p.saleID === sale.id);

    $('main-content').innerHTML = `
      <section class="section-card">
        <div class="section-card-header">
          <div class="section-card-title">${esc(sale.leadName)} ${statusBadge(sale.paymentStatus)}</div>
          <button class="danger btn-sm" id="delete-sale-btn">Delete Sale</button>
        </div>
        <div class="detail-grid">
          <div><div class="kv-label">Sale Date</div><div class="kv-val">${esc(fmtDate(sale.saleDate))}</div></div>
          <div><div class="kv-label">Total Amount</div><div class="kv-val">${esc(aed(sale.totalAmountPaise))}</div></div>
          <div><div class="kv-label">Total Paid</div><div class="kv-val" style="color:var(--green)">${esc(aed(sale.totalPaidPaise))}</div></div>
          <div><div class="kv-label">Balance</div><div class="kv-val" style="color:var(--red)">${esc(aed(sale.remainingBalancePaise))}</div></div>
          <div><div class="kv-label">Invoice #</div><div class="kv-val">${esc(sale.invoiceNumber || 'Not generated')}</div></div>
          <div><div class="kv-label">Due Date</div><div class="kv-val">${esc(fmtDate(sale.nextPaymentDueDate || sale.paymentDueDate))}</div></div>
          <div style="grid-column:1/-1"><div class="kv-label">Notes</div><div class="kv-val">${esc(sale.notes || '—')}</div></div>
        </div>
      </section>

      <section class="section-card">
        <div class="section-card-header"><div class="section-card-title">Payments (${payments.length})</div></div>
        <div class="section-card-body">
          ${payments.length ? payments.map((p) => `
            <div class="list-row">
              <div>
                <div class="row-title">${esc(aed(p.amountPaise))} — ${esc(p.method)}</div>
                <div class="row-sub">${esc(fmtDate(p.paymentDate))}${p.referenceNumber ? ' • Ref: ' + esc(p.referenceNumber) : ''}</div>
              </div>
              <button class="danger btn-sm" data-del-payment="${esc(p.id)}">Delete</button>
            </div>
          `).join('') : '<div class="empty-text">No payments recorded yet.</div>'}
        </div>
      </section>
    `;

    $('delete-sale-btn').onclick = async () => {
      if (!confirm('Delete this sale and its payments?')) return;
      await apiPost('/api/sales/delete', { id: sale.id });
      state.selectedSaleId = null;
      await refresh('Sale deleted.');
    };
  }

  // MARK: - Settings (Admin)
  function renderSettings(actions) {
    const s = state.data.settings || {};
    const users = state.data.users || [];
    actions.innerHTML = `<a class="btn" href="/api/backup/json" target="_blank">Download JSON Backup</a>`;

    $('main-content').innerHTML = `
      <div class="cards-2col">
        <section class="section-card">
          <div class="section-card-header"><div class="section-card-title">Company & Invoice Template</div></div>
          <div class="section-card-body" style="padding:16px">
            <form id="settings-form">
              <div class="form-field"><label>Company Name</label><input name="companyName" value="${esc(s.companyName || '')}"></div>
              <div class="form-field"><label>Reminder Window (Days)</label><input type="number" min="1" max="60" name="reminderWindowDays" value="${esc(s.reminderWindowDays || 7)}"></div>
              <div class="form-grid">
                <div class="form-field"><label>Invoice Style</label>
                  <select name="invoiceTemplateStyle">${INVOICE_STYLES.map((v) => `<option ${s.invoiceTemplateStyle === v ? 'selected' : ''}>${esc(v)}</option>`).join('')}</select>
                </div>
                <div class="form-field"><label>Accent Theme</label>
                  <select name="invoiceAccentTheme">${INVOICE_ACCENTS.map((v) => `<option ${s.invoiceAccentTheme === v ? 'selected' : ''}>${esc(v)}</option>`).join('')}</select>
                </div>
              </div>
              <div class="form-field"><label>Invoice Header Title</label><input name="invoiceHeaderTitle" value="${esc(s.invoiceHeaderTitle || 'INVOICE')}"></div>
              <div class="form-field"><label>Bank Details</label><textarea name="invoiceBankDetails">${esc(s.invoiceBankDetails || '')}</textarea></div>
              <div class="form-field"><label>Footer Notes</label><textarea name="invoiceFooterNotes">${esc(s.invoiceFooterNotes || '')}</textarea></div>
              <button class="primary" type="submit">Save Settings</button>
            </form>
          </div>
        </section>

        <section class="section-card">
          <div class="section-card-header">
            <div class="section-card-title">Users & Access (${users.length})</div>
            <div>
              <button class="secondary btn-sm" id="alloc-leads-settings-btn">Allocate Leads</button>
              <button class="primary btn-sm" id="add-user-btn">+ Add User</button>
            </div>
          </div>
          <div class="section-card-body">
            ${users.map((u) => `
              <div class="list-row">
                <div>
                  <div class="row-title">${esc(u.name)} ${u.isAdmin ? '<span class="badge-pill badge-blue">Admin</span>' : ''} ${!u.isAdmin && u.canUploadLeads ? '<span class="badge-pill badge-teal">Lead Upload</span>' : ''}</div>
                  <div class="row-sub">ID: ${esc(u.userID)} • ${esc(u.position || 'Staff')}</div>
                </div>
                <div>
                  <button class="btn btn-sm" data-edit-user="${esc(u.id)}">Edit</button>
                  ${u.id !== state.data.user.id ? `<button class="danger btn-sm" data-del-user="${esc(u.id)}">Delete</button>` : ''}
                </div>
              </div>
            `).join('')}
          </div>
        </section>
      </div>
    `;

    $('settings-form').onsubmit = async (ev) => {
      ev.preventDefault();
      const fd = new FormData(ev.target);
      await apiPost('/api/settings/save', {
        companyName: fd.get('companyName'),
        reminderWindowDays: Number(fd.get('reminderWindowDays')),
        invoiceTemplateStyle: fd.get('invoiceTemplateStyle'),
        invoiceAccentTheme: fd.get('invoiceAccentTheme'),
        invoiceHeaderTitle: fd.get('invoiceHeaderTitle'),
        invoiceBankDetails: fd.get('invoiceBankDetails'),
        invoiceFooterNotes: fd.get('invoiceFooterNotes')
      });
      await refresh('Settings saved.');
    };
    $('add-user-btn').onclick = () => showUserModal(null);
    if ($('alloc-leads-settings-btn')) $('alloc-leads-settings-btn').onclick = () => showLeadAllocationModal();
  }

  // MARK: - Modals
  function showLeadModal(lead) {
    const isAdmin = !!state.data.user.isAdmin;
    const users = state.data.users || [];
    openModal(lead ? 'Edit Lead' : 'New Lead', `
      <form id="lead-form">
        <div class="form-grid">
          <div class="form-field"><label>Name *</label><input name="name" required value="${esc(lead?.name || '')}"></div>
          <div class="form-field"><label>Phone *</label><input name="phoneNumber" required value="${esc(lead?.phoneNumber || '')}"></div>
          <div class="form-field"><label>Email</label><input name="email" value="${esc(lead?.email || '')}"></div>
          <div class="form-field"><label>Company</label><input name="company" value="${esc(lead?.company || '')}"></div>
          <div class="form-field"><label>Job / Role</label><input name="job" value="${esc(lead?.job || '')}"></div>
          <div class="form-field"><label>Nationality</label><input name="nationality" value="${esc(lead?.nationality || '')}"></div>
          <div class="form-field"><label>Source</label><input name="leadSource" value="${esc(lead?.leadSource || '')}"></div>
          <div class="form-field"><label>Product / Service</label><input name="productOrService" value="${esc(lead?.productOrService || '')}"></div>
          <div class="form-field"><label>Salary (AED)</label><input name="salaryAED" value="${lead?.salaryFils ? esc((lead.salaryFils / 100).toFixed(2)) : ''}"></div>
          <div class="form-field"><label>Age Category</label><input name="ageCategory" value="${esc(lead?.ageCategory || '')}"></div>
          ${isAdmin ? `<div class="form-field full"><label>Assigned To</label>
            <select name="assignedUserID">
              <option value="">Unassigned</option>
              ${users.map((u) => `<option value="${esc(u.userID)}" ${(lead?.assignedUserID || '') === u.userID ? 'selected' : ''}>${esc(u.name)} (${esc(u.userID)})</option>`).join('')}
            </select>
          </div>` : ''}
          <div class="form-field full"><label>Notes</label><textarea name="notes">${esc(lead?.notes || '')}</textarea></div>
        </div>
        <div class="modal-actions">
          <button type="button" class="secondary" id="m-cancel">Cancel</button>
          <button type="submit" class="primary">Save Lead</button>
        </div>
      </form>
    `, (root) => {
      root.querySelector('#m-cancel').onclick = closeModal;
      root.querySelector('#lead-form').onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        const body = Object.fromEntries(fd.entries());
        if (lead) body.id = lead.id;
        await apiPost('/api/leads/save', body);
        closeModal();
        await refresh('Lead saved.');
      };
    });
  }

  function showImportLeadsModal() {
    openModal('Import Leads (CSV)', `
      <form id="import-form">
        <div class="form-field">
          <label>Duplicate Handling</label>
          <select name="duplicateMode">
            <option>Skip Duplicate</option>
            <option>Update Existing</option>
            <option>Import Anyway</option>
          </select>
        </div>
        <div class="form-field">
          <label>Upload CSV File</label>
          <input type="file" id="csv-file-input" accept=".csv,.txt">
        </div>
        <div class="form-field">
          <label>Or Paste CSV Data</label>
          <textarea name="csvText" id="csv-text-area" rows="6" placeholder="Name,Phone,Email,Company,Source,Product / Service,Notes"></textarea>
        </div>
        <div class="modal-actions" style="justify-content:space-between">
          <a class="btn" href="/api/leads/sample-csv" target="_blank">Download Sample CSV</a>
          <div>
            <button type="button" class="secondary" id="m-cancel">Cancel</button>
            <button type="submit" class="primary">Import</button>
          </div>
        </div>
      </form>
    `, (root) => {
      root.querySelector('#m-cancel').onclick = closeModal;
      root.querySelector('#csv-file-input').onchange = async (ev) => {
        const file = ev.target.files?.[0];
        if (file) root.querySelector('#csv-text-area').value = await file.text();
      };
      root.querySelector('#import-form').onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        const res = await apiPost('/api/leads/import', Object.fromEntries(fd.entries()));
        closeModal();
        await refresh(res.message);
      };
    });
  }

  function showLogCallModal(lead) {
    openModal(`Log Call • ${lead.name}`, `
      <form id="call-form">
        <div class="form-field"><label>Outcome</label>
          <select name="outcome">${CALL_OUTCOMES.map((o) => `<option>${esc(o)}</option>`).join('')}</select>
        </div>
        <div class="form-field"><label>Optional Follow-up Date/Time</label><input type="datetime-local" name="followUpDate"></div>
        <div class="form-field"><label>Notes</label><textarea name="notes"></textarea></div>
        <div class="modal-actions">
          <button type="button" class="secondary" id="m-cancel">Cancel</button>
          <button type="submit" class="primary">Save Call</button>
        </div>
      </form>
    `, (root) => {
      root.querySelector('#m-cancel').onclick = closeModal;
      root.querySelector('#call-form').onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        await apiPost('/api/calls/log', { leadID: lead.id, outcome: fd.get('outcome'), followUpDate: fd.get('followUpDate'), notes: fd.get('notes') });
        closeModal();
        await refresh('Call logged.');
      };
    });
  }

  function showNoAnswerModal(lead) {
    openModal(`No Answer • ${lead.name}`, `
      <form id="na-form">
        <div class="form-field"><label>Outcome</label>
          <select name="outcome"><option>No Answer</option><option>Busy</option></select>
        </div>
        <div class="form-field"><label>Retry Follow-up (optional)</label><input type="datetime-local" name="followUpDate"></div>
        <div class="form-field"><label>Notes</label><textarea name="notes"></textarea></div>
        <div class="modal-actions">
          <button type="button" class="secondary" id="m-cancel">Cancel</button>
          <button type="submit" class="primary">Save</button>
        </div>
      </form>
    `, (root) => {
      root.querySelector('#m-cancel').onclick = closeModal;
      root.querySelector('#na-form').onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        await apiPost('/api/leads/no-answer', { leadID: lead.id, outcome: fd.get('outcome'), followUpDate: fd.get('followUpDate'), notes: fd.get('notes') });
        closeModal();
        await refresh('Marked No Answer.');
      };
    });
  }

  function showMoveToProspectModal(lead) {
    openModal(`Move to Prospect • ${lead.name}`, `
      <form id="mp-form">
        <div class="form-field"><label>Prospect Stage</label>
          <select name="stage">${PROSPECT_STAGES.map((s) => `<option ${lead.prospectStage === s ? 'selected' : ''}>${esc(s)}</option>`).join('')}</select>
        </div>
        <div class="form-field"><label>Schedule Follow-up / Meeting (optional)</label><input type="datetime-local" name="followUpDate"></div>
        <div class="form-field"><label>Notes</label><textarea name="notes"></textarea></div>
        <div class="modal-actions">
          <button type="button" class="secondary" id="m-cancel">Cancel</button>
          <button type="submit" class="primary">Move to Prospects</button>
        </div>
      </form>
    `, (root) => {
      root.querySelector('#m-cancel').onclick = closeModal;
      root.querySelector('#mp-form').onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        await apiPost('/api/leads/move-to-prospect', { leadID: lead.id, stage: fd.get('stage'), followUpDate: fd.get('followUpDate'), notes: fd.get('notes') });
        closeModal();
        await refresh('Moved to Prospects.');
      };
    });
  }

  function showProspectStageModal(lead) {
    openModal(`Update Stage • ${lead.name}`, `
      <form id="ps-form">
        <div class="form-field"><label>Action</label>
          <select name="kind">
            <option value="documentReceive">Document Received → Overview Schedule</option>
            <option value="overviewSchedule">Overview Done → Meeting Schedule</option>
            <option value="meetingSchedule">Schedule Meeting</option>
            <option value="meetingDone">Mark Meeting Done</option>
          </select>
        </div>
        <div class="form-field"><label>Meeting Date/Time (if scheduling)</label><input type="datetime-local" name="meetingDate"></div>
        <div class="form-field"><label>Notes</label><textarea name="notes"></textarea></div>
        <div class="modal-actions">
          <button type="button" class="secondary" id="m-cancel">Cancel</button>
          <button type="submit" class="primary">Update Stage</button>
        </div>
      </form>
    `, (root) => {
      root.querySelector('#m-cancel').onclick = closeModal;
      root.querySelector('#ps-form').onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        await apiPost('/api/leads/prospect-action', { leadID: lead.id, kind: fd.get('kind'), completed: true, meetingDate: fd.get('meetingDate'), notes: fd.get('notes') });
        closeModal();
        await refresh('Prospect stage updated.');
      };
    });
  }

  function showMarkLostModal(lead) {
    openModal(`Mark Lost • ${lead.name}`, `
      <form id="lost-form">
        <div class="form-field"><label>Reason</label><input name="reason" value="Not Interested" required></div>
        <div class="form-field"><label>Notes</label><textarea name="notes"></textarea></div>
        <div class="modal-actions">
          <button type="button" class="secondary" id="m-cancel">Cancel</button>
          <button type="submit" class="danger">Mark Lost</button>
        </div>
      </form>
    `, (root) => {
      root.querySelector('#m-cancel').onclick = closeModal;
      root.querySelector('#lost-form').onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        await apiPost('/api/leads/mark-lost', { leadID: lead.id, reason: fd.get('reason'), notes: fd.get('notes') });
        closeModal();
        await refresh('Marked as Lost.');
      };
    });
  }

  function showFollowUpModal(lead, existing, isMeeting) {
    const leads = state.data.leads || [];
    const preLeadId = existing?.leadID || lead?.id || leads[0]?.id || '';
    const cleanNotes = (existing?.notes || '').replace(/^\[Meeting\]\s*/, '');
    openModal(existing ? (isMeeting ? 'Edit Meeting' : 'Edit Follow-up') : (isMeeting ? 'Schedule Meeting' : 'New Follow-up'), `
      <form id="fu-form">
        ${!existing ? `<div class="form-field"><label>Lead *</label>
          <select name="leadID" required>${leads.map((l) => `<option value="${esc(l.id)}" ${l.id === preLeadId ? 'selected' : ''}>${esc(l.name)} (${esc(l.phoneNumber)})</option>`).join('')}</select>
        </div>` : ''}
        <div class="form-field"><label>Date & Time *</label><input type="datetime-local" name="dueDate" required value="${esc(toLocalInput(existing?.dueDate))}"></div>
        <div class="form-field"><label>Notes</label><textarea name="notes">${esc(cleanNotes)}</textarea></div>
        <div class="modal-actions">
          <button type="button" class="secondary" id="m-cancel">Cancel</button>
          <button type="submit" class="primary">Save</button>
        </div>
      </form>
    `, (root) => {
      root.querySelector('#m-cancel').onclick = closeModal;
      root.querySelector('#fu-form').onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        await apiPost('/api/followups/save', {
          id: existing?.id || null,
          leadID: fd.get('leadID') || preLeadId,
          dueDate: fd.get('dueDate'),
          notes: fd.get('notes'),
          isMeeting: existing ? existing.isMeeting : isMeeting
        });
        closeModal();
        await refresh(isMeeting ? 'Meeting saved.' : 'Follow-up saved.');
      };
    });
  }

  function showCompleteFollowUpModal(fu) {
    openModal(`Complete • ${fu.leadName}`, `
      <form id="cfu-form">
        <div class="form-field"><label>Next Step</label>
          <select name="nextStep" id="next-step-sel">
            <option value="done">Complete Only</option>
            <option value="followup">Complete & Schedule Next Follow-up</option>
            <option value="meeting">Complete & Schedule Meeting</option>
            <option value="lost">Complete & Mark Lead Lost</option>
          </select>
        </div>
        <div id="next-date-wrap" class="form-field hidden"><label>Next Date & Time</label><input type="datetime-local" name="nextFollowUpDate"></div>
        <div id="next-notes-wrap" class="form-field hidden"><label>Notes / Reason</label><textarea name="nextNotes"></textarea></div>
        <div class="modal-actions">
          <button type="button" class="secondary" id="m-cancel">Cancel</button>
          <button type="submit" class="primary">Confirm</button>
        </div>
      </form>
    `, (root) => {
      root.querySelector('#m-cancel').onclick = closeModal;
      const sel = root.querySelector('#next-step-sel');
      sel.onchange = () => {
        const v = sel.value;
        root.querySelector('#next-date-wrap').classList.toggle('hidden', v !== 'followup' && v !== 'meeting');
        root.querySelector('#next-notes-wrap').classList.toggle('hidden', v === 'done');
      };
      root.querySelector('#cfu-form').onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        const step = fd.get('nextStep');
        await apiPost('/api/followups/complete', {
          id: fu.id,
          nextFollowUpDate: (step === 'followup' || step === 'meeting') ? fd.get('nextFollowUpDate') : null,
          nextIsMeeting: step === 'meeting',
          nextNotes: fd.get('nextNotes'),
          markLost: step === 'lost',
          lostReason: step === 'lost' ? fd.get('nextNotes') : ''
        });
        closeModal();
        await refresh('Completed.');
      };
    });
  }

  function showCreateSaleModal(lead) {
    const leads = state.data.leads || [];
    const preId = lead?.id || leads[0]?.id || '';
    openModal('New Sale', `
      <form id="sale-form">
        <div class="form-field"><label>Customer / Lead *</label>
          <select name="leadID" required>${leads.map((l) => `<option value="${esc(l.id)}" ${l.id === preId ? 'selected' : ''}>${esc(l.name)} (${esc(l.phoneNumber)})</option>`).join('')}</select>
        </div>
        <div class="form-grid">
          <div class="form-field"><label>Total Amount (AED) *</label><input name="totalAED" required placeholder="5000.00"></div>
          <div class="form-field"><label>Sale Date</label><input type="date" name="saleDate" value="${esc(toDateInput())}"></div>
          <div class="form-field"><label>Payment Due Date</label><input type="date" name="paymentDueDate"></div>
          <div class="form-field"><label>Initial Payment (AED)</label><input name="initialAED" placeholder="0.00"></div>
          <div class="form-field"><label>Payment Method</label>
            <select name="initialPaymentMethod">${PAYMENT_METHODS.map((m) => `<option>${esc(m)}</option>`).join('')}</select>
          </div>
          <div class="form-field"><label>Reference #</label><input name="initialPaymentReference"></div>
          <div class="form-field full"><label>Notes</label><textarea name="notes"></textarea></div>
        </div>
        <div class="modal-actions">
          <button type="button" class="secondary" id="m-cancel">Cancel</button>
          <button type="submit" class="primary">Create Sale</button>
        </div>
      </form>
    `, (root) => {
      root.querySelector('#m-cancel').onclick = closeModal;
      root.querySelector('#sale-form').onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        await apiPost('/api/sales/create', {
          leadID: fd.get('leadID'),
          totalAmountPaise: parseAEDToFils(fd.get('totalAED')),
          saleDate: fd.get('saleDate'),
          paymentDueDate: fd.get('paymentDueDate'),
          initialPaymentPaise: parseAEDToFils(fd.get('initialAED')),
          initialPaymentMethod: fd.get('initialPaymentMethod'),
          initialPaymentReference: fd.get('initialPaymentReference'),
          notes: fd.get('notes'),
          generateInvoice: true,
          markLeadAsWon: true
        });
        closeModal();
        await refresh('Sale created.');
      };
    });
  }

  function showRecordPaymentModal(sale) {
    openModal(`Record Payment • ${sale.leadName}`, `
      <form id="pay-form">
        <div class="form-grid">
          <div class="form-field"><label>Amount (AED) *</label><input name="amountAED" required value="${esc((sale.remainingBalancePaise / 100).toFixed(2))}"></div>
          <div class="form-field"><label>Date</label><input type="date" name="paymentDate" value="${esc(toDateInput())}"></div>
          <div class="form-field"><label>Method</label><select name="method">${PAYMENT_METHODS.map((m) => `<option>${esc(m)}</option>`).join('')}</select></div>
          <div class="form-field"><label>Reference #</label><input name="referenceNumber"></div>
          <div class="form-field full"><label>Notes</label><textarea name="notes"></textarea></div>
        </div>
        <div class="modal-actions">
          <button type="button" class="secondary" id="m-cancel">Cancel</button>
          <button type="submit" class="primary">Save Payment</button>
        </div>
      </form>
    `, (root) => {
      root.querySelector('#m-cancel').onclick = closeModal;
      root.querySelector('#pay-form').onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        await apiPost('/api/payments/record', {
          saleID: sale.id,
          amountPaise: parseAEDToFils(fd.get('amountAED')),
          paymentDate: fd.get('paymentDate'),
          method: fd.get('method'),
          referenceNumber: fd.get('referenceNumber'),
          notes: fd.get('notes')
        });
        closeModal();
        await refresh('Payment recorded.');
      };
    });
  }

  function showExpenseModal(exp) {
    const accounts = state.data.accounts || [];
    openModal(exp ? 'Edit Expense' : 'Add Expense', `
      <form id="exp-form">
        <div class="form-grid">
          <div class="form-field"><label>Category *</label><input name="category" required value="${esc(exp?.category || '')}"></div>
          <div class="form-field"><label>Account</label>
            <select name="accountCode">${accounts.map((a) => `<option value="${esc(a.code)}" ${(exp?.accountCode || '5900') === a.code ? 'selected' : ''}>${esc(a.code)} — ${esc(a.name)}</option>`).join('')}</select>
          </div>
          <div class="form-field"><label>Amount (AED) *</label><input name="amountAED" required value="${exp ? esc((exp.amountFils / 100).toFixed(2)) : ''}"></div>
          <div class="form-field"><label>Paid (AED)</label><input name="paidAED" value="${exp ? esc((exp.paidAmountFils / 100).toFixed(2)) : ''}"></div>
          <div class="form-field"><label>Date</label><input type="date" name="date" value="${esc(toDateInput(exp?.date))}"></div>
          <div class="form-field"><label>Vendor</label><input name="vendor" value="${esc(exp?.vendor || '')}"></div>
          <div class="form-field"><label>Method</label><select name="paymentMethod">${PAYMENT_METHODS.map((m) => `<option ${exp?.paymentMethod === m ? 'selected' : ''}>${esc(m)}</option>`).join('')}</select></div>
          <div class="form-field"><label>Reference #</label><input name="referenceNumber" value="${esc(exp?.referenceNumber || '')}"></div>
          <div class="form-field full"><label>Description</label><textarea name="descriptionText">${esc(exp?.descriptionText || '')}</textarea></div>
        </div>
        <div class="modal-actions">
          <button type="button" class="secondary" id="m-cancel">Cancel</button>
          <button type="submit" class="primary">Save Expense</button>
        </div>
      </form>
    `, (root) => {
      root.querySelector('#m-cancel').onclick = closeModal;
      root.querySelector('#exp-form').onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        const amt = parseAEDToFils(fd.get('amountAED'));
        const paidRaw = String(fd.get('paidAED') || '').trim();
        await apiPost('/api/expenses/save', {
          id: exp?.id || null,
          category: fd.get('category'),
          accountCode: fd.get('accountCode'),
          amountFils: amt,
          paidAmountFils: paidRaw === '' ? amt : parseAEDToFils(paidRaw),
          date: fd.get('date'),
          vendor: fd.get('vendor'),
          paymentMethod: fd.get('paymentMethod'),
          referenceNumber: fd.get('referenceNumber'),
          descriptionText: fd.get('descriptionText')
        });
        closeModal();
        await refresh('Expense saved.');
      };
    });
  }

  function showAccountModal(acc) {
    openModal(acc ? 'Edit Account' : 'Add Account', `
      <form id="acc-form">
        <div class="form-grid">
          <div class="form-field"><label>Code *</label><input name="code" required value="${esc(acc?.code || '')}"></div>
          <div class="form-field"><label>Name *</label><input name="name" required value="${esc(acc?.name || '')}"></div>
          <div class="form-field"><label>Type</label><select name="type">${ACCOUNT_TYPES.map((t) => `<option ${acc?.type === t ? 'selected' : ''}>${esc(t)}</option>`).join('')}</select></div>
          <div class="form-field"><label>Sub-Type</label><input name="subType" value="${esc(acc?.subType || '')}"></div>
          <div class="form-field"><label>Opening Balance (AED)</label><input name="openingAED" value="${acc ? esc((acc.openingBalanceFils / 100).toFixed(2)) : '0.00'}"></div>
          <div class="form-field"><label>Active</label><select name="isActive"><option value="true" ${acc?.isActive !== false ? 'selected' : ''}>Active</option><option value="false" ${acc?.isActive === false ? 'selected' : ''}>Inactive</option></select></div>
          <div class="form-field full"><label>Notes</label><textarea name="notes">${esc(acc?.notes || '')}</textarea></div>
        </div>
        <div class="modal-actions">
          <button type="button" class="secondary" id="m-cancel">Cancel</button>
          <button type="submit" class="primary">Save Account</button>
        </div>
      </form>
    `, (root) => {
      root.querySelector('#m-cancel').onclick = closeModal;
      root.querySelector('#acc-form').onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        await apiPost('/api/accounts/save', {
          id: acc?.id || null,
          code: fd.get('code'),
          name: fd.get('name'),
          type: fd.get('type'),
          subType: fd.get('subType'),
          openingBalanceFils: parseAEDToFils(fd.get('openingAED')),
          isActive: fd.get('isActive') === 'true',
          notes: fd.get('notes')
        });
        closeModal();
        await refresh('Account saved.');
      };
    });
  }

  function showUserModal(u) {
    const allSections = Object.keys(MENU_META);
    const perms = new Set(u?.permissions || []);
    openModal(u ? 'Edit User' : 'Add User', `
      <form id="user-form">
        <div class="form-grid">
          <div class="form-field"><label>Name *</label><input name="name" required value="${esc(u?.name || '')}"></div>
          <div class="form-field"><label>Position</label><input name="position" value="${esc(u?.position || '')}"></div>
          <div class="form-field"><label>User ID *</label><input name="userID" required value="${esc(u?.userID || '')}"></div>
          <div class="form-field"><label>Password ${u ? '(leave blank to keep)' : '* (min 8 chars)'}</label><input type="password" name="password" ${u ? '' : 'required minlength="8"'}></div>
          <div class="form-field full"><label><input type="checkbox" name="isAdmin" ${u?.isAdmin ? 'checked' : ''} style="width:auto;margin-right:6px"> Administrator (Full Access)</label></div>
          <div class="form-field full"><label><input type="checkbox" name="canUploadLeads" ${u?.canUploadLeads ? 'checked' : ''} style="width:auto;margin-right:6px"> Allow Lead Upload / Import (Excel / CSV)</label></div>
          <div class="form-field full">
            <label>Allowed Sections</label>
            <div style="display:grid;grid-template-columns:repeat(2,1fr);gap:6px;margin-top:4px">
              ${allSections.map((s) => `<label style="font-weight:500"><input type="checkbox" name="perm" value="${esc(s)}" ${perms.has(s) ? 'checked' : ''} style="width:auto;margin-right:6px">${esc(s)}</label>`).join('')}
            </div>
          </div>
        </div>
        <div class="modal-actions">
          <button type="button" class="secondary" id="m-cancel">Cancel</button>
          <button type="submit" class="primary">Save User</button>
        </div>
      </form>
    `, (root) => {
      root.querySelector('#m-cancel').onclick = closeModal;
      root.querySelector('#user-form').onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        await apiPost('/api/users/save', {
          id: u?.id || null,
          name: fd.get('name'),
          position: fd.get('position'),
          userID: fd.get('userID'),
          password: fd.get('password'),
          isAdmin: fd.get('isAdmin') === 'on',
          canUploadLeads: fd.get('canUploadLeads') === 'on',
          permissions: fd.getAll('perm')
        });
        closeModal();
        await refresh('User saved.');
      };
    });
  }

  function showLeadAllocationModal() {
    const users = state.data.users || [];
    const activeLeads = (state.data.leads || []).filter((l) => l.status !== 'Lost' && !l.isClient);
    let filterMode = 'unassigned';
    let query = '';
    const selected = new Set();

    const renderList = (root) => {
      const list = activeLeads.filter((l) => {
        if (filterMode === 'unassigned' && l.assignedUserID) return false;
        if (filterMode === 'pool' && !l.isInLeadsPool) return false;
        if (query && ![l.name, l.phoneNumber, l.leadSource, l.assignedUserName].some((v) => (v || '').toLowerCase().includes(query))) return false;
        return true;
      });
      root.querySelector('#alloc-list').innerHTML = list.length ? list.map((l) => `
        <label style="display:flex;align-items:center;gap:10px;padding:7px 4px;border-bottom:1px solid var(--border-subtle);cursor:pointer">
          <input type="checkbox" class="alloc-cb" value="${esc(l.id)}" ${selected.has(l.id) ? 'checked' : ''} style="width:auto">
          <div>
            <div style="font-weight:600">${esc(l.name)}</div>
            <div style="font-size:11.5px;color:var(--text-secondary)">${esc(l.phoneNumber)} • ${esc(l.leadSource || 'No Source')} • Assigned: ${esc(l.assignedUserName || 'Unassigned')}</div>
          </div>
        </label>
      `).join('') : '<div class="empty-text">No matching leads.</div>';
      root.querySelector('#alloc-count').textContent = `${selected.size} selected`;
      root.querySelectorAll('.alloc-cb').forEach((cb) => {
        cb.onchange = () => {
          if (cb.checked) selected.add(cb.value);
          else selected.delete(cb.value);
          root.querySelector('#alloc-count').textContent = `${selected.size} selected`;
        };
      });
    };

    openModal('Allocate Leads to User', `
      <form id="alloc-form">
        <div class="form-grid">
          <div class="form-field"><label>Assign To</label>
            <select name="userID" id="alloc-user-sel">
              <option value="">Unassigned</option>
              ${users.map((u) => `<option value="${esc(u.userID)}">${esc(u.name)} (${esc(u.userID)})</option>`).join('')}
            </select>
          </div>
          <div class="form-field"><label>Filter</label>
            <select id="alloc-filter-sel">
              <option value="unassigned">Unassigned Only</option>
              <option value="pool">Leads Pool</option>
              <option value="all">All Active Leads</option>
            </select>
          </div>
          <div class="form-field full"><label>Search</label>
            <input id="alloc-search" placeholder="Search by name, phone, source…">
          </div>
        </div>
        <div style="display:flex;gap:8px;margin-bottom:8px">
          <button type="button" class="btn btn-sm" id="alloc-select-all">Select Visible</button>
          <button type="button" class="btn btn-sm" id="alloc-clear">Clear</button>
        </div>
        <div id="alloc-list" style="max-height:260px;overflow-y:auto;border:1px solid var(--border);border-radius:8px;padding:6px 10px"></div>
        <div class="modal-actions" style="justify-content:space-between;align-items:center">
          <span id="alloc-count" style="font-size:12px;color:var(--text-secondary)">0 selected</span>
          <div>
            <button type="button" class="secondary" id="m-cancel">Cancel</button>
            <button type="submit" class="primary">Allocate Selected</button>
          </div>
        </div>
      </form>
    `, (root) => {
      renderList(root);
      root.querySelector('#m-cancel').onclick = closeModal;
      root.querySelector('#alloc-filter-sel').onchange = (ev) => { filterMode = ev.target.value; renderList(root); };
      root.querySelector('#alloc-search').oninput = (ev) => { query = ev.target.value.toLowerCase(); renderList(root); };
      root.querySelector('#alloc-select-all').onclick = () => {
        root.querySelectorAll('.alloc-cb').forEach((cb) => { cb.checked = true; selected.add(cb.value); });
        root.querySelector('#alloc-count').textContent = `${selected.size} selected`;
      };
      root.querySelector('#alloc-clear').onclick = () => {
        selected.clear();
        renderList(root);
      };
      root.querySelector('#alloc-form').onsubmit = async (ev) => {
        ev.preventDefault();
        const res = await apiPost('/api/leads/allocate', {
          userID: root.querySelector('#alloc-user-sel').value,
          leadIDs: Array.from(selected)
        });
        closeModal();
        await refresh(res.message);
      };
    });
  }

  function bindSearch() {
    const el = $('view-search');
    if (!el) return;
    el.oninput = (ev) => {
      state.search = ev.target.value;
      const pos = ev.target.selectionStart;
      renderMain();
      const next = $('view-search');
      if (next) { next.focus(); next.setSelectionRange(pos, pos); }
    };
  }

  // Global delegated events
  document.addEventListener('click', async (ev) => {
    const navBtn = ev.target.closest('[data-nav]');
    if (navBtn) { setSection(navBtn.getAttribute('data-nav')); return; }

    const lf = ev.target.closest('[data-lead-filter]');
    if (lf) { state.leadFilter = lf.getAttribute('data-lead-filter'); renderMain(); return; }

    const sf = ev.target.closest('[data-stage-filter]');
    if (sf) { state.prospectStageFilter = sf.getAttribute('data-stage-filter'); renderMain(); return; }

    const fut = ev.target.closest('[data-fu-tab]');
    if (fut) { state.followUpTab = fut.getAttribute('data-fu-tab'); renderMain(); return; }

    const mt = ev.target.closest('[data-meeting-tab]');
    if (mt) { state.meetingTab = mt.getAttribute('data-meeting-tab'); renderMain(); return; }

    const slf = ev.target.closest('[data-sales-filter]');
    if (slf) { state.salesFilter = slf.getAttribute('data-sales-filter'); renderMain(); return; }

    const af = ev.target.closest('[data-acc-filter]');
    if (af) { state.accountTypeFilter = af.getAttribute('data-acc-filter'); renderMain(); return; }

    const rt = ev.target.closest('[data-report-tab]');
    if (rt) { state.reportTab = rt.getAttribute('data-report-tab'); renderMain(); return; }

    const ps = ev.target.closest('[data-prospect-step]');
    if (ps) {
      const lead = state.data.leads.find((l) => l.id === ps.getAttribute('data-prospect-step'));
      if (lead) showProspectStageModal(lead);
      return;
    }

    const cs = ev.target.closest('[data-create-sale]');
    if (cs) {
      const lead = state.data.leads.find((l) => l.id === cs.getAttribute('data-create-sale'));
      if (lead) showCreateSaleModal(lead);
      return;
    }

    const cfu = ev.target.closest('[data-complete-fu]');
    if (cfu) {
      const fu = state.data.followUps.find((f) => f.id === cfu.getAttribute('data-complete-fu'));
      if (fu) showCompleteFollowUpModal(fu);
      return;
    }

    const efu = ev.target.closest('[data-edit-fu]');
    if (efu) {
      const fu = state.data.followUps.find((f) => f.id === efu.getAttribute('data-edit-fu'));
      if (fu) showFollowUpModal(null, fu, fu.isMeeting);
      return;
    }

    const dfu = ev.target.closest('[data-del-fu]');
    if (dfu) {
      if (!confirm('Delete this item?')) return;
      await apiPost('/api/followups/delete', { id: dfu.getAttribute('data-del-fu') });
      await refresh('Deleted.');
      return;
    }

    const gi = ev.target.closest('[data-gen-invoice]');
    if (gi) {
      const res = await apiPost('/api/sales/generate-invoice', { id: gi.getAttribute('data-gen-invoice') });
      await refresh(res.message);
      return;
    }

    const rp = ev.target.closest('[data-record-payment]');
    if (rp) {
      const sale = state.data.sales.find((s) => s.id === rp.getAttribute('data-record-payment'));
      if (sale) showRecordPaymentModal(sale);
      return;
    }

    const dp = ev.target.closest('[data-del-payment]');
    if (dp) {
      if (!confirm('Delete this payment?')) return;
      await apiPost('/api/payments/delete', { id: dp.getAttribute('data-del-payment') });
      await refresh('Payment deleted.');
      return;
    }

    const ee = ev.target.closest('[data-edit-exp]');
    if (ee) {
      const exp = state.data.expenses.find((e) => e.id === ee.getAttribute('data-edit-exp'));
      if (exp) showExpenseModal(exp);
      return;
    }

    const de = ev.target.closest('[data-del-exp]');
    if (de) {
      if (!confirm('Delete this expense?')) return;
      await apiPost('/api/expenses/delete', { id: de.getAttribute('data-del-exp') });
      await refresh('Expense deleted.');
      return;
    }

    const ea = ev.target.closest('[data-edit-acc]');
    if (ea) {
      const acc = state.data.accounts.find((a) => a.id === ea.getAttribute('data-edit-acc'));
      if (acc) showAccountModal(acc);
      return;
    }

    const da = ev.target.closest('[data-del-acc]');
    if (da) {
      if (!confirm('Delete this account?')) return;
      await apiPost('/api/accounts/delete', { id: da.getAttribute('data-del-acc') });
      await refresh('Account deleted.');
      return;
    }

    const rl = ev.target.closest('[data-restore-lead]');
    if (rl) {
      await apiPost('/api/leads/restore', { leadID: rl.getAttribute('data-restore-lead') });
      await refresh('Lead restored.');
      return;
    }

    const eu = ev.target.closest('[data-edit-user]');
    if (eu) {
      const u = (state.data.users || []).find((x) => x.id === eu.getAttribute('data-edit-user'));
      if (u) showUserModal(u);
      return;
    }

    const du = ev.target.closest('[data-del-user]');
    if (du) {
      if (!confirm('Delete this user?')) return;
      await apiPost('/api/users/delete', { id: du.getAttribute('data-del-user') });
      await refresh('User deleted.');
      return;
    }

    if (ev.target.closest('a, button')) return;

    const openLead = ev.target.closest('[data-open-lead]');
    if (openLead) { const id = openLead.getAttribute('data-open-lead'); if (id) openLeadDetail(id); return; }

    const openSale = ev.target.closest('[data-open-sale]');
    if (openSale) { const id = openSale.getAttribute('data-open-sale'); if (id) openSaleDetail(id); return; }
  });

  // Shell controls
  $('modal-close-btn').onclick = closeModal;
  $('modal-backdrop').onclick = (ev) => { if (ev.target === $('modal-backdrop')) closeModal(); };
  $('menu-toggle-btn').onclick = () => $('sidebar').classList.toggle('open');
  $('settings-btn').onclick = () => setSection('Settings');
  $('theme-toggle-btn').onclick = () => {
    const cur = document.documentElement.getAttribute('data-theme');
    const next = cur === 'dark' ? 'light' : 'dark';
    document.documentElement.setAttribute('data-theme', next);
    localStorage.setItem('lf-theme', next);
  };
  $('signout-btn').onclick = async () => {
    const form = document.createElement('form');
    form.method = 'POST';
    form.action = '/logout';
    const inp = document.createElement('input');
    inp.type = 'hidden';
    inp.name = '_lf_form';
    inp.value = csrfToken();
    form.appendChild(inp);
    document.body.appendChild(form);
    form.submit();
  };

  const savedTheme = localStorage.getItem('lf-theme');
  if (savedTheme) document.documentElement.setAttribute('data-theme', savedTheme);

  refresh().catch((err) => {
    $('main-content').innerHTML = `<div class="empty-text">Failed to load: ${esc(err.message)}</div>`;
  });
})();
