import 'dart:async';
import 'package:flutter/material.dart';
import 'resources.dart';

class ResourceScreen extends StatefulWidget {
  const ResourceScreen({super.key,required this.engine});
  final ResourceEngine engine;
  @override State<ResourceScreen> createState()=>_ResourceScreenState();
}
class _ResourceScreenState extends State<ResourceScreen>{
  late final e=widget.engine;
  late Future<Map<String,dynamic>> data;
  Timer? timer; bool busy=false; int count=1; String? selected;
  Future<Map<String,dynamic>> load() async=>{'state':await e.db.snapshot(),'plots':await e.plots(),'options':await e.options(),'used':await e.used()};
  @override void initState(){super.initState();data=load();timer=Timer.periodic(const Duration(seconds:1),(_){if(mounted&&!busy)setState(()=>data=load());});}
  @override void dispose(){timer?.cancel();super.dispose();}
  Future<void> act(Future<dynamic> Function() f) async {if(busy)return;setState(()=>busy=true);try{await f();await e.collect();}catch(err){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('$err')));}finally{if(mounted)setState((){busy=false;data=load();});}}
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(e.forest?'Ormancılık':'Maden')),body:FutureBuilder<Map<String,dynamic>>(future:data,builder:(context,s){
    if(s.hasError)return Center(child:Text('${s.error}'));if(!s.hasData)return const Center(child:CircularProgressIndicator());
    final d=s.data!,state=d['state'] as Map<String,int>,plots=d['plots'] as List;
    final options=(d['options'] as List).where((r)=>r['Seviye']<=state['level']!).toList();
    final empty=plots.where((r)=>r['product_id']==null).length;
    if(state['level']!<e.unlock)return Center(child:Text('Seviye ${e.unlock} gerekli'));
    return ListView(padding:const EdgeInsets.all(16),children:[Text('Nakit: ${(state['cash']!/100).toStringAsFixed(2)} TL'),Text('Depo: ${d['used']} / ${state['capacity']}'),Text('Alan: ${plots.length} • Boş: $empty'),
      if(plots.isEmpty) FilledButton(onPressed:busy?null:()=>act(()=>e.expand(1)),child:Text(e.forest?'5 alan satın al • 30.000 TL':'5 saha satın al • 50.000 TL')) else ...[
        Row(children:[const Text('Adet: '),IconButton(onPressed:count>1?()=>setState(()=>count--):null,icon:const Icon(Icons.remove)),Text('$count'),IconButton(onPressed:()=>setState(()=>count++),icon:const Icon(Icons.add))]),
        OutlinedButton(onPressed:busy?null:()=>act(()=>e.expand(count)),child:Text('Ek alan: ${e.forest?15000:25000} TL / adet')),
        DropdownButton<String>(isExpanded:true,value:selected,hint:const Text('Hammadde seç'),items:[for(final r in options) DropdownMenuItem(value:r['Ürün ID'] as String,child:Text('${r[e.forest?'Ağaç':'Ad']} • ${r[e.forest?'Dikim TL':'Maliyet TL']} TL • ${r['Süre sn']} sn'))],onChanged:(v)=>setState(()=>selected=v)),
        FilledButton(onPressed:busy||selected==null||count>empty?null:()=>act(()=>e.startResource(selected!,count)),child:Text(e.forest?'Dikim yap':'Çıkarma başlat')),
        FilledButton(onPressed:busy?null:()=>act(()=>e.gather()),child:const Text('Tüm hazır ürünleri topla')),
        for(final r in plots) ListTile(title:Text('Alan ${r['id']} • ${r['name']??'Boş'}'),subtitle:r['ready_at']==null?null:Text((r['ready_at'] as int)<=e.now()?'Toplamaya hazır':'Kalan: ${((r['ready_at']-e.now())/1000).ceil()} sn'),trailing:r['ready_at']==null?null:(r['ready_at'] as int)<=e.now()?IconButton(onPressed:busy?null:()=>act(()=>e.gather(plotId:r['id'] as int)),icon:const Icon(Icons.inventory)):IconButton(icon:const Icon(Icons.cancel_outlined),onPressed:busy?null:() async {final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('İşlem iptal edilsin mi?'),content:const Text('Maliyet iade edilmez.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Vazgeç')),TextButton(onPressed:()=>Navigator.pop(c,true),child:const Text('İptal et'))]));if(ok==true&&mounted)await act(()=>e.cancelResource(r['id'] as int));}))
      ]]);}));
}
