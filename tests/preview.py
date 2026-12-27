"""Run with Python, Playwright and installed Chrome. Covers only the offline design."""
from pathlib import Path
from playwright.sync_api import sync_playwright

source = next(Path(__file__).resolve().parents[1].glob('SleepHealth-*V1.html'))
with sync_playwright() as p:
    b = p.chromium.launch(channel="chrome", headless=True)
    page = b.new_page(offline=True, reduced_motion="reduce")
    errors = []
    page.on('pageerror', lambda e: errors.append(str(e)))
    page.on('request', lambda r: errors.append(r.url) if r.url.startswith('http') else None)
    page.set_default_timeout(2500)
    page.goto(source.as_uri())

    def click(action, v=None):
        extra = '' if v is None else f'[data-value="{v}"]'
        page.locator(f'[data-act="{action}"]'+extra).filter(visible=True).first.click()

    def check():
        assert page.evaluate("document.body.scrollWidth<=innerWidth"), page.viewport_size
        assert not errors, errors
        assert not any(s in page.locator("body").inner_text() for s in ('undefined','NaN','null'))

    for width,height in [(320,660),(375,720),(390,844),(430,932),(768,900),(1366,850)]:
        page.set_viewport_size({'width':width,'height':height})
        for scheme in ('light','dark'):
            page.emulate_media(color_scheme=scheme)
            page.reload()
            check()
            assert '7小时42分' in page.locator('.hero-val').text_content()
            assert len(page.locator('.nap-item').all())==2
            click('naps')
            assert '38分钟' in page.locator('dialog').inner_text()
            click('close')
            click('trend')
            check()
            click('range','90')
            click('metric','bed')
            check()
            click('ai')
            check()
            print(width,scheme,'OK')

    page.reload()
    click('prev')
    assert page.locator('.nap-item').count()==1
    click('next')
    click('detail')
    seek=page.locator('#seek')
    rect=seek.bounding_box()
    old=page.locator('#readout').inner_text()
    page.mouse.move(rect['x']+5,rect['y']+12)
    page.mouse.down()
    page.mouse.move(rect['x']+rect['width']*.45,rect['y']+12,steps=6)
    page.mouse.up()
    assert page.locator('#readout').inner_text()!=old
    click('score')
    click('back')
    click('close')
    click('date')
    click('pick',85)
    assert '暂无夜间数据' in page.locator('.hero').inner_text()
    assert page.locator('.nap-item').count()==1
    click('report')
    check()
    click('close')
    click('trend')
    for period in (7,30,90):
        click('range',period)
        for metric in ('sleep','bed','deep','rem','score'):
            click('metric',metric)
            assert page.locator('.bars button').count()==period
            check()
    click('day',89)
    assert '7小时42分' in page.locator('dialog').text_content()
    click('close')
    click('ai')
    click('ask')
    page.fill('[name=q]','小睡多久 <i>Test</i>')
    page.press('[name=q]','Enter')
    assert '38分钟' in page.locator('.ai-turn').last.inner_text()
    assert page.locator('.ai-turn i').count()==0
    click('retry')
    assert page.locator('.ai-turn').count()==2
    click('clear')
    assert page.locator('.ai-turn').count()==0
    click('sleep')
    click('settings')
    click('goal')
    page.locator('#goal').press('ArrowRight')
    click('save')
    assert '8小时15分' in page.locator('dialog').inner_text()
    for section in ('health','model','privacy'):
        click(section)
        click('back')
    click('close')
    check()
    for i in range(90):
        page.evaluate('(i)=>{state.idx=i;render()}',i)
        check()
        page.evaluate("""() => {
            const d=current()
            for(const key of (d.missing ? ['naps','report'] : ['naps','detail','score','report'])){
                modal(key)
                if(/undefined|NaN|null|Infinity/.test(document.querySelector('dialog').innerText))throw Error(d.date+key)
                sheet.close()
            }
        }""")
    assert not errors, errors
    print('Offline interactions, 90 dates, charts, settings and chat OK')
    b.close()
