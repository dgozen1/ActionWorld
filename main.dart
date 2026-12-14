import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'database.dart';
import 'farm.dart';
import 'production.dart';
import 'facilities.dart';
import 'market.dart';
import 'market_screen.dart';
import 'resources.dart';
import 'resource_screen.dart';

final dbProvider=FutureProvider<GameDatabase>((ref) async {
  final db=await GameDatabase.open();
  ref.onDispose(()=>unawaited(db.close()));
  await db.initialize(); await MarketEngine(db).tick(); await ProductionEngine(db).collect(); return db;
});
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const ProviderScope(child:GameApp()));
}
class GameApp extends StatelessWidget {
  const GameApp({super.key});
  @override Widget build(BuildContext context)=>MaterialApp(title:'Ekonomi Simülasyonu',theme:ThemeData(colorSchemeSeed:Colors.teal),darkTheme:ThemeData(colorSchemeSeed:Colors.teal,brightness:Brightness.dark),home:const Home());
}
class Home extends ConsumerWidget {
  const Home({super.key});
  @override Widget build(BuildContext context,WidgetRef ref)=>ref.watch(dbProvider).when(data:(db)=>GameScreen(db:db),loading:()=>const Scaffold(body:Center(child:CircularProgressIndicator())),error:(e,s)=>Scaffold(body:Center(child:Text('$e'))));
}
class GameScreen extends StatefulWidget {
  final GameDatabase db;
  const GameScreen({super.key,required this.db});
  @override State<GameScreen> createState()=>_GameScreenState();
}
class _GameScreenState extends State<GameScreen> {
  late final ProductionEngine engine=ProductionEngine(widget.db);
  late Future<Map<String,dynamic>> data;
  Timer? timer; bool busy=false,care=false; int tab=0,count=1; String? crop;
  @override void initState(){super.initState();data=load();timer=Timer.periodic(const Duration(seconds:1),(_){if(mounted&&!busy){action(() async {});}});}
  @override void dispose(){timer?.cancel();super.dispose();}
  Future<Map<String,dynamic>> load() async=>{'state':await widget.db.snapshot(),'plots':await engine.rows('SELECT f.*,p.name FROM farm_plots f LEFT JOIN products p ON p.id=f.crop_id ORDER BY f.id'),'crops':await engine.definitions('crops.json'),'stock':await engine.rows('SELECT p.name,i.quantity FROM inventory i JOIN products p ON p.id=i.product_id WHERE i.quantity>0'),'used':await engine.used(),'upgrade':await engine.upgradeCost(count)};
  Future<void> action(Future<dynamic> Function() fn) async {if(busy)return;setState(()=>busy=true);try{await fn();await engine.collect();}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('$e')));}finally{if(mounted)setState((){busy=false;data=load();});}}
  Future<void> openFacilities(String sector) async {await Navigator.push(context,MaterialPageRoute(builder:(_)=>FacilitiesScreen(engine:engine,sector:sector)));if(mounted)setState(()=>data=load());}
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Ekonomi Simülasyonu V0.6.0')),bottomNavigationBar:NavigationBar(selectedIndex:tab,onDestinationSelected:(v)=>setState(()=>tab=v),destinations:const [NavigationDestination(icon:Icon(Icons.home),label:'Ana ekran'),NavigationDestination(icon:Icon(Icons.grass),label:'Çiftlik'),NavigationDestination(icon:Icon(Icons.warehouse),label:'Depo')]),body:FutureBuilder<Map<String,dynamic>>(future:data,builder:(context,s){if(s.hasError)return Center(child:Text('${s.error}'));if(!s.hasData)return const Center(child:CircularProgressIndicator());final d=s.data!;final state=d['state'] as Map<String,int>;final plots=d['plots'] as List;final crops=(d['crops'] as List).where((r)=>r['Seviye']<=state['level']!).toList();final empty=plots.where((r)=>r['crop_id']==null).length;return ListView(padding:const EdgeInsets.all(16),children:[Text('Nakit: ${(state['cash']!/100).toStringAsFixed(2)} TL'),Text('Seviye ${state['level']} • XP ${state['xp']}'),Text('Depo: ${d['used']} / ${state['capacity']}'),const Divider(),if(tab==0)...[for(final name in ['Çiftlik','Depo','Fabrikalar','Şehir Merkezi','Pazar','Maden','Ormancılık','İnşaat','Lojistik','Enerji','Banka','Borsa']) ListTile(title:Text(name),subtitle:Text(['Çiftlik','Depo','Fabrikalar','Şehir Merkezi','Pazar'].contains(name)?'Açık':name=='Maden'?(state['level']!>=5?'Açık':'Seviye 5'):name=='Ormancılık'?(state['level']!>=8?'Açık':'Seviye 8'):'Sonraki sürüm'),onTap:['Maden','Ormancılık'].contains(name)?() async {await Navigator.push(context,MaterialPageRoute(builder:(_)=>ResourceScreen(engine:ResourceEngine(widget.db,name=='Ormancılık'))));if(mounted)setState(()=>data=load());}:name=='Pazar'?() async {await Navigator.push(context,MaterialPageRoute(builder:(_)=>MarketScreen(engine:MarketEngine(widget.db))));if(mounted)setState(()=>data=load());}:name=='Çiftlik'?()=>setState(()=>tab=1):name=='Depo'?()=>setState(()=>tab=2):['Fabrikalar','Şehir Merkezi'].contains(name)?()=>openFacilities(name):null)],if(tab!=0)...[Row(children:[const Text('Adet: '),IconButton(onPressed:count>1?()=>setState((){count--;data=load();}):null,icon:const Icon(Icons.remove)),Text('$count'),IconButton(onPressed:()=>setState((){count++;data=load();}),icon:const Icon(Icons.add))])],if(tab==1)...[OutlinedButton(onPressed:()=>openFacilities('Çiftlik'),child:const Text('Çiftlik tesisleri')),Text('Boş tarla: $empty'),DropdownButton<String>(value:crop, hint:const Text('Mahsul seç'),items:[for(final c in crops) DropdownMenuItem(value:c['Ürün ID'] as String,child:Text('${c['Ad']} • ${c['Tohum TL']} TL'))],onChanged:(v)=>setState(()=>crop=v)),SwitchListTile(title:const Text('Bakımlı yetiştirme (+%50 maliyet)'),value:care,onChanged:(v)=>setState(()=>care=v)),FilledButton(onPressed:busy||crop==null||count>empty?null:()=>action(()=>engine.plant(crop!,count,care)),child:const Text('Ekim yap')),FilledButton(onPressed:busy||crop==null||empty==0?null:()=>action(()=>engine.plant(crop!,empty,care)),child:const Text('Tüm boş tarlalara ek')),FilledButton(onPressed:busy?null:()=>action(engine.harvest),child:const Text('Hazır mahsulleri hasat et')),OutlinedButton(onPressed:busy?null:()=>action(()=>engine.buyPlots(count)),child:const Text('Tarla satın al')),for(final p in plots) ListTile(title:Text('Tarla ${p['id']} • ${p['name']??'Boş'}'),subtitle:p['ready_at']==null?null:Text((p['ready_at'] as int)<=engine.now()?'Hasada hazır':'Kalan: ${((p['ready_at']-engine.now())/1000).ceil()} sn'),trailing:p['crop_id']==null?null:IconButton(icon:const Icon(Icons.delete_outline),onPressed:busy?null:()async{final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Mahsul kaldırılsın mı?'),content:const Text('Maliyet iade edilmez.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Vazgeç')),TextButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Kaldır'))]));if(ok==true&&mounted)await action(()=>engine.clearPlot(p['id'] as int));}))],if(tab==2)...[Text('Geliştirme maliyeti: ${(d['upgrade']/100).toStringAsFixed(2)} TL'),FilledButton(onPressed:busy?null:()=>action(()=>engine.upgrade(count)),child:const Text('Depoyu geliştir')),for(final p in d['stock'] as List) ListTile(title:Text(p['name'] as String),trailing:Text('${p['quantity']}'))]]); }));
}
