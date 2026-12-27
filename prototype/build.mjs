import {readFileSync,writeFileSync} from 'node:fs'
const read=file=>readFileSync(new URL(file,import.meta.url),'utf8').replaceAll('\r\n','\n').trim()
const css=['home','pages','app','preview'].map(n=>read(n+'.css')).join('\n')
const js=['data','art','home','pages','app'].map(n=>read(n+'.js')).join('\n')
const doc=`<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; frame-src 'self'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; img-src data:; connect-src 'none'; form-action 'none'; base-uri 'none'">
<title>眠记 · iPhone 16 Pro</title>
<style>${css}</style>
</head>
<body>
<div id="app"></div>
<dialog id="sheet" aria-labelledby="sheetTitle"></dialog>
<script>
'use strict'
function startApp(){
${js}
}
${read('preview.js')}
</script>
</body>
</html>
`
writeFileSync(new URL('../SleepHealth-交互设计稿-V1.html',import.meta.url),doc)
