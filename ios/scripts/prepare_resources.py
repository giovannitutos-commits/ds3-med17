import base64,hashlib,json,pathlib,zipfile,io
root=pathlib.Path(__file__).resolve().parents[1]
parts=sorted((root/'resource-parts').glob('*.b64'))
assert parts, 'Resource parts are missing'
data=base64.b64decode(''.join(p.read_text().strip() for p in parts),validate=True)
manifest=json.loads((root/'resource-manifest.json').read_text())
assert hashlib.sha256(data).hexdigest()==manifest['bundle_sha256'],'Resource archive checksum mismatch'
out=root/'Resources';out.mkdir(exist_ok=True)
with zipfile.ZipFile(io.BytesIO(data)) as z:
 for name in z.namelist():
  assert pathlib.PurePosixPath(name).name==name,'Unexpected path'
  content=z.read(name)
  assert hashlib.sha256(content).hexdigest()==manifest['files'][name],name
  (out/name).write_bytes(content)
print(f"Verified {len(manifest['files'])} resources, {manifest['profiles']} PSA profiles, {manifest['actions']} routines")

audio_manifest=json.loads((root/'audio-manifest.json').read_text())
audio=base64.b64decode(''.join(p.read_text().strip() for p in sorted((root/'audio-parts').glob('*.b64'))),validate=True)
assert hashlib.sha256(audio).hexdigest()==audio_manifest['bundle_sha256']
with zipfile.ZipFile(io.BytesIO(audio)) as z:
 for name in z.namelist():
  assert pathlib.PurePosixPath(name).name==name
  content=z.read(name)
  assert hashlib.sha256(content).hexdigest()==audio_manifest['files'][name]
  (out/name).write_bytes(content)
print('Verified audio resources:',len(audio_manifest['files']))

# Android permits null enum maps and localizes catalog strings at runtime.
# Normalize only presentation fields for Swift's nonoptional Codable models.
translations=json.loads((out/'catalog_pt-BR.json').read_text())
def localized(text):
 return translations.get(text,text)
for name in ['profiles.json','learning.json']:
 value=json.loads((out/name).read_text())
 parameters=[param for profile in value for param in profile['parameters']] if name=='profiles.json' else value
 for param in parameters:
  param['enum']=param.get('enum') or {}
  param['description']=localized(param['description'])
  param['enum']={key:localized(text) for key,text in param['enum'].items()}
 (out/name).write_text(json.dumps(value,ensure_ascii=False))
value=json.loads((out/'actions.json').read_text())
for group in value:
 for action in group['actions']:
  for field in ['name','tip']:action[field]=localized(action[field])
  action['results']=[localized(text) for text in action['results']]
(out/'actions.json').write_text(json.dumps(value,ensure_ascii=False))
value=json.loads((out/'help.json').read_text())
for entry in value:entry['text']=localized(entry['text'])
(out/'help.json').write_text(json.dumps(value,ensure_ascii=False))
for file in out.glob('*.dtc.txt'):
 lines=[]
 raw=file.read_bytes()
 try:text=raw.decode('utf-8')
 except UnicodeDecodeError:text=raw.decode('cp1252',errors='replace')
 for line in text.splitlines():
  fields=line.split(';')
  if len(fields)>=4:
   fields[2]=localized(fields[2]);fields[3]=localized(fields[3])
  lines.append(';'.join(fields))
 file.write_text('\n'.join(lines))
print('Normalized optional enum maps and Portuguese presentation strings; ECU commands unchanged')
