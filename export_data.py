import argparse,json,hashlib
from pathlib import Path
from openpyxl import load_workbook

def export(source,out):
 w=load_workbook(source,data_only=True); out.mkdir(parents=True,exist_ok=True)
 def rows(n):
  it=iter(w[n].values); h=next(it); return [dict(zip(h,r)) for r in it if any(v is not None for v in r)]
 def unique(rs,k):
  ids=[r[k] for r in rs]; assert None not in ids and len(ids)==len(set(ids)),k; return set(ids)
 p=rows('Ürünler'); f=rows('Tesisler'); r=rows('Reçeteler'); rules=rows('Ana Kural Kataloğu'); pi=unique(p,'Ürün ID'); fi=unique(f,'Tesis ID'); ri=unique(r,'Reçete ID'); unique(rules,'Kimlik')
 inputs=rows('Reçete Girdileri'); outputs=rows('Reçete Çıktıları')
 for x in inputs+outputs: assert x['Ürün ID'] in pi and x['Reçete ID'] in ri and x['Miktar']>0,x
 for x in r:
  assert x['Tesis ID'] in fi and x['Süre sn']>0,x
  for key,rr in [('inputs',inputs),('outputs',outputs)]:
   x[key]=[a for a in rr if a['Reçete ID']==x['Reçete ID']]; assert x[key],x
 for n in ['Mahsuller','Madenler','Orman','İnşaat Malzemeleri','Enerji Malzemeleri']:
  for x in rows(n): assert x['Ürün ID'] in pi,x
 for x in p: assert x['Referans TL']>0,x
 data={'products':p,'facilities':f,'recipes':r,'game_rules':rules}
 for k,n in {'crops':'Mahsuller','mining':'Madenler','forestry':'Orman','logistics':'Lojistik','stocks':'Borsa','markets':'Piyasa Parametreleri','achievements':'Başarımlar','game_parameters':'Oyun Parametreleri'}.items(): data[k]=rows(n)
 for k,ns in {'construction':['İnşaat','İnşaat Malzemeleri','Gayrimenkul'],'energy':['Enerji Santralleri','Enerji Malzemeleri'],'banking':['Banka Mevduat','Banka Kredi','Kredi Limitleri'],'progression':['XP ve Seviye','Oyuncu Unvanları']}.items(): data[k]={n:rows(n) for n in ns}
 manifest={'schema_version':1,'data_version':'0.0.2.18','source_sha256':hashlib.sha256(source.read_bytes()).hexdigest(),'files':{},'warnings':['Katalogdaki kaynak teyidi gerekli kayıtlar uygulama öncesi incelenmelidir.','Alan adları kaynak Excel ile aynıdır; TL değerleri henüz kuruşa dönüştürülmedi.']}
 for k,v in data.items():
  path=out/(k+'.json'); path.write_text(json.dumps(v,ensure_ascii=False,indent=2,allow_nan=False),encoding='utf-8'); assert json.loads(path.read_text())==v; manifest['files'][path.name]={'sha256':hashlib.sha256(path.read_bytes()).hexdigest(),'count':len(v) if isinstance(v,list) else {n:len(a) for n,a in v.items()}}
 (out/'manifest.json').write_text(json.dumps(manifest,ensure_ascii=False,indent=2),encoding='utf-8'); print(json.dumps(manifest['files'],ensure_ascii=False))
if __name__=='__main__':
 a=argparse.ArgumentParser();a.add_argument('source',type=Path);a.add_argument('output',type=Path);v=a.parse_args();export(v.source,v.output)
