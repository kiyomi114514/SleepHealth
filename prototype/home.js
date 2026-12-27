function header() {
  const tabs = [
    ['sleep', 'moon', '睡眠'],
    ['trend', 'chart', '趋势'],
    ['ai', 'spark', 'AI 顾问']
  ];
  return `<header class="topbar">
    <div class="topbar-in">
      <div class="brand">
        <span class="brand-mark" aria-hidden="true">
          <span class="brand-moon">${icon('moon', 16)}</span>
          <span class="brand-star">${icon('spark', 9)}</span>
        </span>
        <span class="brand-name">眠记</span>
      </div>
      <nav class="nav" aria-label="主导航">
        ${tabs.map(([id, ic, label]) => {
          const on = state.tab === id;
          return `<button type="button" class="nav-btn${on ? ' on' : ''}" data-act="${id}"${on ? ' aria-current="page"' : ''}>${icon(ic, 17)}<span>${label}</span></button>`;
        }).join('')}
      </nav>
      <div class="top-end">
        <span class="sim-tag">模拟数据</span>
        <button type="button" class="iconbtn" data-act="settings" aria-label="设置" title="设置">${icon('settings', 18)}</button>
      </div>
    </div>
  </header>`;
}

function home(d) {
  if (!d) return '';
  const total = Array.isArray(days) ? days.length : 0;
  const isFirst = state.idx <= 0;
  const isLast = total > 0 && state.idx >= total - 1;
  const title = isLast ? '昨夜睡眠' : '夜间睡眠';
  const naps = Array.isArray(d.naps) ? d.naps : [];
  const napMin = typeof d.nap === 'number'
    ? d.nap
    : naps.reduce((sum, n) => sum + (n.min || 0), 0);
  const shownNaps = naps.slice(0, 2);
  const extraNaps = naps.length - shownNaps.length;

  const heroHtml = d.missing
    ? `<section class="hero hero-empty" aria-label="暂无睡眠记录">
        <div class="hero-body">
          <span class="hero-empty-tag">${icon('moon', 14)}<span>无夜间记录</span></span>
          <span class="hero-empty-title">暂无夜间数据</span>
          <span class="hero-reason">这晚不计入平均时长。</span>
        </div>
        <div class="scenery" aria-hidden="true">${nightArt()}</div>
      </section>`
    : `<button type="button" class="hero" data-act="detail" aria-label="查看睡眠详情">
        <span class="hero-body">
          <span class="hero-val">${big(d.sleep)}</span>
          <span class="hero-times">
            <span class="hero-time">${icon('bed', 15)}<span>入睡 ${esc(d.start)}</span></span>
            <span class="hero-sep" aria-hidden="true"></span>
            <span class="hero-time">${icon('sun', 15)}<span>醒来 ${esc(d.end)}</span></span>
          </span>
          ${d.reason ? `<span class="hero-reason">${esc(d.reason)}</span>` : ''}
          <span class="hero-more"><span>查看详情</span>${icon('right', 14)}</span>
        </span>
        <span class="scenery" aria-hidden="true">${nightArt()}</span>
      </button>`;

  const stagesHtml = d.missing
    ? `<section class="card stages-card" aria-label="睡眠阶段">
        <div class="card-head">
          <span class="card-title">睡眠阶段</span>
        </div>
        <div class="stages-empty">
          <div class="stages-ghost" aria-hidden="true"></div>
          <p class="muted">暂无可展示的睡眠阶段分布</p>
        </div>
      </section>`
    : `<section class="card stages-card" aria-label="睡眠阶段">
        <button type="button" class="card-head-btn" data-act="detail" aria-label="查看睡眠阶段详情">
          <span class="card-title">睡眠阶段</span>
          <span class="card-arrow" aria-hidden="true">${icon('right', 16)}</span>
        </button>
        <div class="stages-body">${strip(d)}</div>
      </section>`;

  const napsBody = naps.length > 0
    ? `<span class="naps-summary">
        <span class="naps-total">${esc(dur(napMin))}</span>
        <span class="naps-count">共 ${naps.length} 次</span>
      </span>
      <span class="nap-list">
        ${shownNaps.map(n => `<span class="nap-item">
          <span class="nap-span">${esc(n.start)}–${esc(n.end)}</span>
          <span class="nap-dur">${esc(dur(n.min))}</span>
        </span>`).join('')}
        ${extraNaps > 0 ? `<span class="nap-more">另有 ${extraNaps} 次小睡</span>` : ''}
      </span>`
    : `<span class="naps-empty">
        <span class="naps-zero">暂无小睡记录</span>
        <span class="naps-sub">小睡单独统计，不计入夜间时长</span>
      </span>`;

  const hasTip = !d.missing && d.tip;
  const tipTag = hasTip ? '今晚建议' : '睡眠洞察';
  const tipText = hasTip ? d.tip : '这晚缺少记录，查看近期睡眠时长。';

  return `<div class="page-head">
    <h1 class="page-title">${title}</h1>
    <div class="date-ctl" role="group" aria-label="切换日期">
      <button type="button" class="date-nav" data-act="prev" aria-label="上一天"${isFirst ? ' disabled' : ''}>${icon('left', 16)}</button>
      <button type="button" class="date-pick" data-act="date" aria-label="选择日期">${icon('calendar', 15)}<span>${esc(d.label)}</span></button>
      <button type="button" class="date-nav" data-act="next" aria-label="下一天"${isLast ? ' disabled' : ''}>${icon('right', 16)}</button>
    </div>
  </div>
  ${heroHtml}
  <div class="home-grid">
    ${stagesHtml}
    <button type="button" class="card card-btn naps-card" data-act="naps" aria-label="查看零星小睡">
      <span class="card-head">
        <span class="naps-label">
          <span class="naps-ico" aria-hidden="true">${icon('sun', 15)}</span>
          <span class="card-title">零星小睡</span>
        </span>
        <span class="card-arrow" aria-hidden="true">${icon('right', 16)}</span>
      </span>
      ${napsBody}
    </button>
  </div>
  <button type="button" class="card card-btn tip-bar" data-act="report" aria-label="查看睡眠报告">
    <span class="tip-badge" aria-hidden="true">${icon('spark', 16)}</span>
    <span class="tip-copy">
      <span class="tip-tag">${tipTag}</span>
      <span class="tip-text">${esc(tipText)}</span>
    </span>
    <span class="card-arrow" aria-hidden="true">${icon('arrow', 16)}</span>
  </button>`;
}
