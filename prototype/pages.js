function _subEsc(v) {
  return String(v == null ? '' : v)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function trendPage() {
  const st = typeof state !== 'undefined' && state ? state : {};
  const range = [7, 30, 90].includes(Number(st.range)) ? Number(st.range) : 7;
  const metrics = [
    { id: 'sleep', label: '时长' },
    { id: 'bed', label: '作息' },
    { id: 'deep', label: '深睡' },
    { id: 'rem', label: 'REM' },
    { id: 'score', label: '评分' }
  ];
  const metric = metrics.some(m => m.id === st.metric) ? st.metric : 'sleep';
  const activeMetric = metrics.find(m => m.id === metric);
  const graphHtml = typeof trendGraph === 'function' ? (trendGraph() || '') : '';
  const summaryList = typeof summaries === 'function' ? (summaries() || []) : [];

  const rangeBtns = [7, 30, 90].map(days => {
    const on = days === range;
    return `<button type="button" class="trend-seg-btn${on ? ' is-active' : ''}" data-act="range" data-value="${days}" aria-pressed="${on}">${days}天</button>`;
  }).join('');

  const metricBtns = metrics.map(m => {
    const on = m.id === metric;
    return `<button type="button" class="trend-tab${on ? ' is-active' : ''}" data-act="metric" data-value="${m.id}" aria-pressed="${on}">${m.label}</button>`;
  }).join('');

  const summaryHtml = Array.isArray(summaryList) && summaryList.length
    ? `<div class="trend-grid">${summaryList.slice(0, 3).map(item => `
        <article class="trend-stat">
          <div class="trend-stat-name">${_subEsc(item && item.name)}</div>
          <div class="trend-stat-val">${_subEsc(item && item.value)}</div>
          <p class="trend-stat-note">${_subEsc(item && item.note)}</p>
        </article>`).join('')}
      </div>`
    : `<div class="trend-empty">暂无足够的对比摘要数据</div>`;

  return `
    <section class="trend-page" aria-label="睡眠趋势">
      <header class="trend-head">
        <div class="trend-title-wrap">
          <h1 class="trend-title">睡眠趋势</h1>
          <p class="trend-sub">近 ${range} 天 · ${_subEsc(activeMetric ? activeMetric.label : '时长')}变化与阶段对比</p>
        </div>
        <div class="trend-seg" role="group" aria-label="时间范围">${rangeBtns}</div>
      </header>

      <div class="trend-tabs" role="group" aria-label="指标切换">${metricBtns}</div>

      <section class="trend-card" aria-label="趋势图表">
        <div class="trend-card-head">
          <span class="trend-card-label">${_subEsc(activeMetric ? activeMetric.label : '时长')}走势</span>
          <span class="trend-card-meta">点选日期查看详情</span>
        </div>
        <div class="trend-graph">${graphHtml || '<div class="trend-empty">当前时间范围暂无睡眠记录</div>'}</div>
      </section>

      <section class="trend-sec" aria-label="规律与对比摘要">
        <h2 class="trend-sec-title">对比与基线</h2>
        ${summaryHtml}
      </section>
    </section>`;
}

function aiPage(d) {
  const st = typeof state !== 'undefined' && state ? state : {};
  const chat = Array.isArray(st.chat) ? st.chat : [];
  const hasData = Boolean(
    d &&
    typeof d === 'object' &&
    Object.keys(d).length > 0 &&
    !d.empty &&
    !d.missing &&
    d.hasData !== false &&
    !(('sleep' in d) && d.sleep == null) &&
    !(('total' in d) && d.total == null)
  );
  const labelText = d && d.label ? String(d.label) : '暂无选中记录';
  const hasChat = chat.length > 0;

  const prompts = [
    { tag: '深睡质量', q: '深睡时间和上周相比怎么样？' },
    { tag: '作息规律', q: '我的作息规律吗？' },
    { tag: '近期回顾', q: '总结一下我最近一周的睡眠变化' },
    { tag: '入睡时机', q: '结合我的记录，平时几点睡更合适？' }
  ];

  const guideHtml = `
    <section class="ai-guide" aria-label="引导问题">
      <div>
        <h2 class="ai-guide-title">想从哪里开始了解睡眠？</h2>
        <p class="ai-guide-sub">${hasData
          ? `选择一个问题，或直接输入。`
          : '当前暂无可用睡眠记录，可以查看近期睡眠趋势；有记录后可查看详细数据依据。'}</p>
      </div>
      <div class="ai-prompts">
        ${prompts.map(p => `
          <button type="button" class="ai-prompt" data-act="ask" data-value="${_subEsc(p.q)}">
            <span class="ai-prompt-k">${_subEsc(p.tag)}</span>
            <span class="ai-prompt-q">${_subEsc(p.q)}</span>
          </button>`).join('')}
      </div>
    </section>`;

  const threadHtml = `
    <div class="ai-thread" aria-label="对话记录">
      ${chat.map(item => `
        <div class="ai-turn">
          <div class="ai-msg ai-msg-user">
            <div class="ai-bubble"><p class="ai-text">${_subEsc(item && item.q)}</p></div>
          </div>
          <div class="ai-msg ai-msg-ai">
            <div class="ai-bubble">
              <div class="ai-role">AI 睡眠顾问 · 本地模拟</div>
              <p class="ai-text">${_subEsc(item && item.a)}</p>
            </div>
          </div>
        </div>`).join('')}
    </div>
    <div class="ai-follow" aria-label="继续追问">
      <span class="ai-follow-label">继续追问</span>
      <div class="ai-chips">
        ${prompts.map(p => `<button type="button" class="ai-chip" data-act="ask" data-value="${_subEsc(p.q)}">${_subEsc(p.q)}</button>`).join('')}
      </div>
    </div>`;

  return `
    <section class="ai-page" aria-label="AI 睡眠顾问">
      <header class="ai-head">
        <div class="ai-head-top">
          <div class="ai-title-wrap">
            <div class="ai-title-row">
              <h1 class="ai-title">AI 顾问</h1>
              <span class="ai-badge"><span class="ai-dot" aria-hidden="true"></span>本地模拟</span>
            </div>
            <div class="ai-meta">
              <span class="ai-day">${_subEsc(labelText)}</span>
              <span>本地规则解读，不上传个人记录</span>
            </div>
          </div>
          <div class="ai-actions" role="group" aria-label="顾问操作">
            <button type="button" class="ai-act ai-act-primary" data-act="report">报告</button>
            <button type="button" class="ai-act" data-act="detail"${hasData ? '' : ' disabled aria-disabled="true" title="暂无数据，无法查看依据"'}>查看依据</button>
            <button type="button" class="ai-act" data-act="retry"${hasChat ? '' : ' disabled aria-disabled="true"'}>重新生成</button>
            <button type="button" class="ai-act" data-act="clear"${hasChat ? '' : ' disabled aria-disabled="true"'}>清除记录</button>
          </div>
        </div>
      </header>

      <div class="ai-stage">
        ${hasChat ? threadHtml : guideHtml}
      </div>

      <div class="ai-composer">
        <form id="askForm" class="ai-form" autocomplete="off">
          <input class="ai-input" type="text" name="q" maxlength="150" placeholder="${hasChat ? '继续追问，例如：今晚几点睡更好？' : '输入关于深睡、作息或入睡时间的问题…'}" aria-label="输入睡眠问题">
          <button type="submit" class="ai-send">发送</button>
        </form>
        <p class="ai-foot">${hasData ? '回答由本地模拟生成，仅供日常作息参考，不作医疗诊断。' : '当前无可用数据，无法打开详情依据；回答由本地模拟生成，不作医疗诊断。'}</p>
      </div>
    </section>`;
}
