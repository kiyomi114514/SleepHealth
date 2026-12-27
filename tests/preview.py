"""Run with Python, Playwright and installed Chrome. Covers only the offline design."""
from pathlib import Path
from playwright.sync_api import sync_playwright, expect

source = next(Path(__file__).resolve().parents[1].glob('SleepHealth-*V1.html'))
with sync_playwright() as p:
    b = p.chromium.launch(channel="chrome", headless=True)
    page = b.new_page(offline=True, reduced_motion="reduce")
    errors = []
    page.on('pageerror', lambda e: errors.append(str(e)))
    page.on('request', lambda r: errors.append(r.url) if r.url.startswith('http') else None)
    page.set_default_timeout(2500)
    for width,height in [(1366,768),(1920,1080),(800,940)]:
        page.set_viewport_size(dict(width=width,height=height))
        page.goto(source.as_uri())
        frame = page.frame_locator('#device iframe')
        frame.locator('.hero').wait_for()
        f = page.frames[-1]
        assert f.evaluate('[innerWidth,innerHeight]') == [402,874]
        assert f.evaluate("""() => {
            const rect=s=>document.querySelector(s).getBoundingClientRect()
            return rect('.i-title').top>=62 && rect('.tip-bar').bottom<rect('.i-dock').top
                && rect('.naps-card').top>rect('.stages-card').bottom
                && rect('.i-dock').bottom<=840 && document.body.scrollWidth===402
        }""")
        bounds=page.locator('#device').bounding_box()
        assert bounds['y'] > 0 and bounds['y']+bounds['height'] < height
        frame.locator('.hero').click()
        assert frame.locator('dialog').is_visible()
        frame.locator('[data-act=close]').click()
        frame.locator('[data-act=trend]').click()
        frame.locator('[data-act=ai]').click()
        frame.locator('[data-act=settings]').click()
        frame.locator('[data-act=privacy]').click()
        frame.locator('[data-act=reset]').click()
        frame.locator('.hero').wait_for()
        print('402 x 874 preview OK at',width,height)
    page.close()
    page = b.new_page(offline=True,reduced_motion='reduce',has_touch=True,is_mobile=True,device_scale_factor=3,
                      viewport={'width':402,'height':874},user_agent='Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148 Safari/604.1')
    page.on('pageerror', lambda e: errors.append(str(e)))
    page.on('request', lambda r: errors.append(r.url) if r.url.startswith('http') else None)
    page.set_default_timeout(3000)
    page.goto(source.as_uri())
    assert not page.locator('iframe').count()
    cdp=page.context.new_cdp_session(page)
    def swipe(x,y,dx,dy):
        for i in range(9):
            point={'x': x+dx*i/8,'y':y+dy*i/8}
            cdp.send('Input.dispatchTouchEvent',{'type':'touchMove' if i else 'touchStart','touchPoints':[point]})
        cdp.send('Input.dispatchTouchEvent',{'type':'touchEnd','touchPoints':[]})
    swipe(92,183,175,0)
    expect(page.locator('.nap-item')).to_have_count(1)
    assert page.locator('.nap-item').count()==1 and not page.locator('dialog').is_visible()
    swipe(313,183,-175,0)
    expect(page.locator('.nap-item')).to_have_count(2)
    page.locator('.hero').tap()
    page.locator('dialog').wait_for()
    head=page.locator('.sheet-top').bounding_box()
    swipe(170,head['y']+25,0,110)
    assert not page.locator('dialog').is_visible()
    print('Touch day swipe, hero tap, sheet dismissal OK')

    def click(action, v=None):
        extra = '' if v is None else f'[data-value="{v}"]'
        page.locator(f'[data-act="{action}"]'+extra).filter(visible=True).first.click()

    def check():
        assert page.evaluate("document.body.scrollWidth<=innerWidth"), page.viewport_size
        assert not errors, errors
        assert not any(s in page.locator("body").inner_text() for s in ('undefined','NaN','null'))

    for width,height in [(320,660),(390,844),(402,728),(402,874)]:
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
    page.reload()
    for i in range(90):
        page.evaluate("""() => {
            const click=selector => document.querySelector(selector).click()
            for(const key of ['naps','detail','score','report']){
                const button=document.querySelector('[data-act="'+key+'"]')
                if(!button)continue
                button.click()
                const dialog=document.querySelector('dialog')
                if(!dialog.open || /undefined|NaN|null|Infinity/.test(dialog.innerText))throw Error(key)
                click('[data-act=close]')
            }
        }""")
        check()
        if i<89: page.locator('[data-act=prev]').evaluate('el=>el.click()')
    assert page.locator('[data-act=prev]').is_disabled()
    assert not errors, errors
    print('Offline interactions, 90 dates, charts, settings and chat OK')
    b.close()
