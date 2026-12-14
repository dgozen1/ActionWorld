import 'package:flutter/material.dart';
import 'market.dart';
class MarketScreen extends StatefulWidget {
  final MarketEngine engine;
  const MarketScreen({super.key,required this.engine});
  @override State<MarketScreen> createState()=>_MarketScreenState();
}
class _MarketScreenState extends State<MarketScreen>{
  late Future<List<Map<String,dynamic>>> data=widget.engine.quotes();
  String filter=''; bool busy=false;
  void refresh()=>setState(()=>data=widget.engine.quotes());
  Future<void> trade(Map<String,dynamic> r,bool buy) async {
    final price=await widget.engine.unitPrice(r['price'] as int,buy); if(!mounted)return;
    final controller=TextEditingController(text:'1');
    final qty=await showDialog<int>(context:context,builder:(c)=>AlertDialog(title:Text('${r['name']} ${buy?'al':'sat'}'),content:Column(mainAxisSize:MainAxisSize.min,children:[Text('Birim: ${(price/100).toStringAsFixed(2)} TL'),TextField(controller:controller,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Adet'))]),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('İptal')),FilledButton(onPressed:()=>Navigator.pop(c,int.tryParse(controller.text)),child:const Text('Onayla'))]));
    controller.dispose();if(qty==null||!mounted)return;setState(()=>busy=true);
    try{await widget.engine.trade(r['id'] as String,qty,buy,price);}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('$e')));}finally{if(mounted){setState(()=>busy=false);refresh();}}
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Pazar'),actions:[IconButton(onPressed:busy?null:refresh,icon:const Icon(Icons.refresh))]),body:Column(children:[TextField(decoration:const InputDecoration(labelText:'Ürün ara'),onChanged:(v)=>setState(()=>filter=v.toLowerCase())),Expanded(child:FutureBuilder<List<Map<String,dynamic>>>(future:data,builder:(c,s){if(s.hasError)return Text('${s.error}');if(!s.hasData)return const Center(child:CircularProgressIndicator());final items=s.data!.where((r)=>r['name'].toString().toLowerCase().contains(filter)).toList();return ListView.builder(itemCount:items.length,itemBuilder:(c,i){final r=items[i];return ListTile(title:Text('${r['name']}'),subtitle:Text('Satış: ${(r['price']/100).toStringAsFixed(2)} TL • Stok: ${r['quantity']}'),trailing:Row(mainAxisSize:MainAxisSize.min,children:[TextButton(onPressed:busy?null:()=>trade(r,true),child:const Text('Al')),TextButton(onPressed:busy?null:()=>trade(r,false),child:const Text('Sat'))]));});}))]));
}
