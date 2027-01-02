import json,os
t=json.load(open('project/tokens.json'))
s=open('src/bundle.src.js').read().replace('__TOKENS__',json.dumps(t,ensure_ascii=True))
assert '</script' not in s.lower() and '<!--' not in s
os.makedirs('project/components',exist_ok=True)
open('project/components/bundle.js','w').write(s)
open('project/bundle.js','w').write(s)
print('bundle',len(s))
