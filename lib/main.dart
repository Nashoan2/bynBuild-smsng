import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]);
  runApp(const BrowserApp());
}

class BrowserApp extends StatefulWidget {
  const BrowserApp({super.key});
  @override
  State<BrowserApp> createState() => _BrowserAppState();
}

class _BrowserAppState extends State<BrowserApp> {
  bool dark = false;
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'متصفّح',
    theme: ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff6750a4), brightness: dark ? Brightness.dark : Brightness.light), scaffoldBackgroundColor: dark ? const Color(0xff101014) : const Color(0xfff6f4fa)),
    home: BrowserHome(onTheme: (v) => setState(() => dark = v), dark: dark),
  );
}

class BrowserTab {
  BrowserTab(this.controller, {this.url = '', this.title = 'علامة تبويب جديدة', this.private = false});
  final WebViewController controller;
  String url, title;
  bool private, loading = false;
}

class BrowserHome extends StatefulWidget {
  const BrowserHome({super.key, required this.onTheme, required this.dark});
  final ValueChanged<bool> onTheme;
  final bool dark;
  @override
  State<BrowserHome> createState() => _BrowserHomeState();
}

class _BrowserHomeState extends State<BrowserHome> {
  final TextEditingController address = TextEditingController();
  final TextEditingController findText = TextEditingController();
  final List<BrowserTab> tabs = [];
  final List<Map<String, String>> bookmarks = [];
  final List<Map<String, String>> history = [];
  final List<String> saved = [];
  SharedPreferences? prefs;
  int active = 0;
  bool addressFocused = false, showFind = false, desktop = false, privateMode = false, bottomAddress = true;
  String searchEngine = 'Google';
  String? undoUrl;
  BrowserTab? get current => tabs.isEmpty ? null : tabs[active.clamp(0, tabs.length - 1)];
  static const Color accent = Color(0xff6750a4);

  @override
  void initState() { super.initState(); _init(); }
  Future<void> _init() async {
    prefs = await SharedPreferences.getInstance();
    bookmarks.addAll((prefs!.getStringList('bookmarks') ?? []).map((e) { final p=e.split('|'); return {'title':p.first,'url':p.length>1?p.sublist(1).join('|'):''}; }));
    history.addAll((prefs!.getStringList('history') ?? []).map((e) { final p=e.split('|'); return {'title':p.first,'url':p.length>1?p.sublist(1).join('|'):''}; }));
    saved.addAll(prefs!.getStringList('saved') ?? []);
    searchEngine = prefs!.getString('engine') ?? 'Google';
    bottomAddress = prefs!.getBool('bottomAddress') ?? true;
    _newTab();
  }
  Future<void> _persist() async {
    if (prefs == null) return;
    await prefs!.setStringList('bookmarks', bookmarks.map((e) => '${e['title']}|${e['url']}').toList());
    await prefs!.setStringList('history', history.map((e) => '${e['title']}|${e['url']}').toList());
    await prefs!.setStringList('saved', saved);
  }
  BrowserTab _makeTab({bool secret = false}) {
    late WebViewController c;
    c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (url) { if (!mounted) return; final t=tabs.firstWhere((x)=>identical(x.controller,c),orElse:()=>BrowserTab(c)); setState(() { t.url=url; t.loading=true; if (identical(current,t)) address.text=url; }); },
        onPageFinished: (url) async { if (!mounted) return; final t=tabs.firstWhere((x)=>identical(x.controller,c),orElse:()=>BrowserTab(c)); final title=await c.getTitle() ?? url; if (!mounted) return; setState(() { t.url=url; t.title=title; t.loading=false; if (identical(current,t)) address.text=url; }); if (!t.private) { history.removeWhere((e)=>e['url']==url); history.insert(0, {'title':title,'url':url}); if(history.length>500) history.removeLast(); _persist(); } },
        onWebResourceError: (e) { if (e.isForMainFrame == true && mounted) _toast('تعذّر تحميل الصفحة: ${e.description}'); },
        onNavigationRequest: (r) => NavigationDecision.navigate,
      ));
    return BrowserTab(c, private: secret);
  }
  void _newTab({bool secret = false, String? url}) {
    final t = _makeTab(secret: secret); tabs.add(t); active=tabs.length-1;
    setState(() {});
    if (url != null) _navigate(url); else address.clear();
  }
  void _closeTab(int i) {
    if (tabs.length == 1) { tabs[0] = _makeTab(secret: privateMode); active=0; setState((){}); address.clear(); return; }
    tabs.removeAt(i); if(active>=tabs.length) active=tabs.length-1; setState((){}); address.text=current?.url ?? '';
  }
  String _normalize(String raw) {
    final s=raw.trim(); if(s.isEmpty) return '';
    final uri=Uri.tryParse(s);
    if(uri != null && uri.hasScheme && (uri.scheme=='http'||uri.scheme=='https')) return s;
    if(!s.contains(' ') && s.contains('.') && !s.startsWith('.')) return 'https://$s';
    final q=Uri.encodeComponent(s);
    switch(searchEngine) { case 'DuckDuckGo': return 'https://duckduckgo.com/?q=$q'; case 'Bing': return 'https://www.bing.com/search?q=$q'; case 'Yahoo': return 'https://search.yahoo.com/search?p=$q'; default: return 'https://www.google.com/search?q=$q'; }
  }
  Future<void> _navigate([String? value]) async {
    final raw=value ?? address.text; final url=_normalize(raw); if(url.isEmpty) return;
    FocusScope.of(context).unfocus(); address.text=url;
    try { await current?.controller.loadRequest(Uri.parse(url)); } catch(e) { _toast('تعذّر فتح الرابط'); }
  }
  void _toast(String s) { if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s), behavior: SnackBarBehavior.floating, duration: const Duration(seconds: 2))); }
  Future<void> _back() async { if(await current?.controller.canGoBack() ?? false) { await current!.controller.goBack(); } else { _home(); } }
  Future<void> _forward() async { if(await current?.controller.canGoForward() ?? false) await current!.controller.goForward(); }
  void _home() { setState(() { address.clear(); showFind=false; }); }
  Future<void> _bookmark() async {
    final t=current; if(t==null || t.url.isEmpty) { _toast('افتح صفحة أولاً'); return; }
    if(bookmarks.any((b)=>b['url']==t.url)) { _toast('الصفحة موجودة في المفضلة'); return; }
    bookmarks.insert(0, {'title':t.title,'url':t.url}); await _persist(); _toast('أُضيفت إلى المفضلة');
  }
  Future<void> _share(String url) async { if(url.isEmpty) return; await Share.share(url); }
  Future<void> _find() async { setState(()=>showFind=true); await Future.delayed(const Duration(milliseconds:100)); await current?.controller.runJavaScript("window.find(${_js(findText.text)},false,false,true)"); }
  String _js(String s) => "'${s.replaceAll('\\','\\\\').replaceAll("'", "\\'").replaceAll('\n',' ')}'";
  Future<void> _desktop(bool v) async {
    desktop=v; final c=current?.controller; if(c!=null) { await c.setUserAgent(v ? 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/120 Safari/537.36' : ''); final u=current!.url; if(u.isNotEmpty) await c.reload(); } setState((){});
  }
  void _menu() => showModalBottomSheet(context:context, isScrollControlled:true, showDragHandle:true, builder:(ctx)=>SafeArea(child: Padding(padding:const EdgeInsets.fromLTRB(16,8,16,24), child: Column(mainAxisSize:MainAxisSize.min, children:[
    Row(children:[const Expanded(child:Text('القائمة الرئيسية',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold))), IconButton(onPressed:()=>Navigator.pop(ctx),icon:const Icon(Icons.close))]),
    GridView.count(shrinkWrap:true, physics:const NeverScrollableScrollPhysics(), crossAxisCount:4, childAspectRatio:1.18, children:[
      _menuItem(ctx,Icons.add,'تبويب جديد',()=>_newTab()), _menuItem(ctx,Icons.visibility_off,'الوضع السري',()=>_newTab(secret:true)),
      _menuItem(ctx,Icons.star_outline,'المفضلة',()=>_showList('المفضلة',bookmarks)), _menuItem(ctx,Icons.history,'السجل',()=>_showList('السجل',history)),
      _menuItem(ctx,Icons.download_outlined,'التنزيلات',()=>_showDownloads()), _menuItem(ctx,Icons.bookmark_outline,'الصفحات المحفوظة',()=>_showSaved()),
      _menuItem(ctx,Icons.find_in_page,'بحث بالصفحة',()=>_openFind()), _menuItem(ctx,widget.dark?Icons.light_mode:Icons.dark_mode,'المظهر',(){widget.onTheme(!widget.dark);}),
      _menuItem(ctx,Icons.settings,'الإعدادات',()=>_settings()), _menuItem(ctx,Icons.tune,'تخصيص',()=>_settings()),
    ])
  ]))));
  Widget _menuItem(BuildContext ctx,IconData icon,String label,VoidCallback action)=>InkWell(onTap:(){Navigator.pop(ctx);action();},borderRadius:BorderRadius.circular(16),child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[CircleAvatar(backgroundColor:accent.withOpacity(.12),child:Icon(icon,color:accent)),const SizedBox(height:6),Text(label,style:const TextStyle(fontSize:12))]));
  void _openFind(){ setState(()=>showFind=true); }
  void _showList(String title,List<Map<String,String>> items) => Navigator.push(context,MaterialPageRoute(builder:(_)=>SavedListPage(title:title,items:items,onOpen:(u){Navigator.pop(context);_navigate(u);},onDelete:(i){setState(()=>items.removeAt(i));_persist();} ,onAdd: title=='المفضلة'?_bookmark:null)));
  void _showSaved()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>SimpleListPage(title:'الصفحات المحفوظة',items:saved,onOpen:(u){Navigator.pop(context);_navigate(u);} ,onDelete:(i){setState(()=>saved.removeAt(i));_persist();})));
  void _showDownloads()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const InfoPage(title:'التنزيلات',message:'يعتمد تنزيل الملفات على دعم موقع الويب ومحرك Android WebView.')));
  void _settings()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>SettingsPage(engine:searchEngine,bottomAddress:bottomAddress,onEngine:(v)async{searchEngine=v;await prefs?.setString('engine',v);},onPosition:(v)async{bottomAddress=v;await prefs?.setBool('bottomAddress',v);if(mounted)setState((){});},onClear:()async{history.clear();bookmarks.clear();saved.clear();await _persist();},onTheme:widget.onTheme,dark:widget.dark)));
  Widget _addressBar() => Container(margin:const EdgeInsets.fromLTRB(12,8,12,8),padding:const EdgeInsets.symmetric(horizontal:8),decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(22)),child:Row(children:[IconButton(visualDensity:VisualDensity.compact,onPressed:()=>_siteInfo(),icon:Icon(current?.url.startsWith('https:')==true?Icons.lock_outline:Icons.info_outline,size:20)),Expanded(child:TextField(controller:address,textDirection:TextDirection.ltr, textAlign:TextAlign.left, keyboardType:TextInputType.url, textInputAction:TextInputAction.go,onSubmitted:(v)=>_navigate(v),decoration:const InputDecoration(hintText:'ابحث أو أدخل عنوان موقع',border:InputBorder.none, isDense:true,contentPadding:EdgeInsets.symmetric(vertical:12)))),IconButton(onPressed:()=>_navigate(),icon:const Icon(Icons.search)),PopupMenuButton<String>(icon:const Icon(Icons.more_vert),onSelected:_pageAction,itemBuilder:(_)=>const [PopupMenuItem(value:'refresh',child:Text('تحديث الصفحة')),PopupMenuItem(value:'bookmark',child:Text('إضافة للمفضلة')),PopupMenuItem(value:'save',child:Text('حفظ الصفحة')),PopupMenuItem(value:'find',child:Text('بحث داخل الصفحة')),PopupMenuItem(value:'desktop',child:Text('وضع سطح المكتب')),PopupMenuItem(value:'copy',child:Text('نسخ الرابط')),PopupMenuItem(value:'share',child:Text('مشاركة الرابط'))]) ]));
  Future<void> _pageAction(String action) async { final t=current; if(t==null)return; switch(action){case 'refresh': await t.controller.reload(); break; case 'bookmark': await _bookmark(); break; case 'save': if(t.url.isEmpty){_toast('افتح صفحة أولاً');break;} if(!saved.contains(t.url)){saved.insert(0,t.url);await _persist();}_toast('تم حفظ رابط الصفحة');break; case 'find': _openFind();break; case 'desktop': await _desktop(!desktop);_toast(desktop?'تم تفعيل وضع سطح المكتب':'تم إيقاف وضع سطح المكتب');break; case 'copy': await Clipboard.setData(ClipboardData(text:t.url));_toast('تم نسخ الرابط');break; case 'share': await _share(t.url);break;} }
  void _siteInfo()=>showModalBottomSheet(context:context,showDragHandle:true,builder:(ctx)=>Padding(padding:const EdgeInsets.all(20),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[Text(current?.url.startsWith('https:')==true?'اتصال مشفّر HTTPS':'الاتصال غير مشفّر',style:const TextStyle(fontWeight:FontWeight.bold,fontSize:18)),const SizedBox(height:8),SelectableText(current?.url??'صفحة البداية',textDirection:TextDirection.ltr),const SizedBox(height:12),const Text('أذونات الموقع تُدار من إعدادات Android لهذا التطبيق.'),const SizedBox(height:12),FilledButton(onPressed:()=>Navigator.pop(ctx),child:const Text('حسناً'))])));
  Widget _bottomBar()=>SafeArea(top:false,child:Container(padding:const EdgeInsets.symmetric(vertical:5),decoration:BoxDecoration(color:Theme.of(context).colorScheme.surface,elevation:8),child:Row(mainAxisAlignment:MainAxisAlignment.spaceEvenly,children:[IconButton(onPressed:_back,icon:const Icon(Icons.arrow_back)),IconButton(onPressed:_forward,icon:const Icon(Icons.arrow_forward)),IconButton(onPressed:_home,icon:const Icon(Icons.home_outlined)),InkWell(onTap:_tabsPage,child:Padding(padding:const EdgeInsets.all(9),child:Badge(label:Text('${tabs.length}'),child:const Icon(Icons.tab_outlined)))),IconButton(onPressed:_menu,icon:const Icon(Icons.menu))])));
  void _tabsPage()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>TabsPage(tabs:tabs,active:active,onSelect:(i){setState(()=>active=i);Navigator.pop(context);address.text=current?.url??'';},onClose:(i){setState(()=>_closeTab(i));},onNew:(){Navigator.pop(context);_newTab();},onPrivate:(){Navigator.pop(context);_newTab(secret:true);} )));
  Widget _homePage()=>Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[Container(width:76,height:76,decoration:BoxDecoration(color:accent.withOpacity(.13),borderRadius:BorderRadius.circular(25)),child:const Icon(Icons.public,color:accent,size:42)),const SizedBox(height:18),const Text('متصفّح',style:TextStyle(fontSize:27,fontWeight:FontWeight.bold)),const SizedBox(height:6),Text('تصفّح الإنترنت بسهولة',style:TextStyle(color:Theme.of(context).colorScheme.onSurfaceVariant)),const SizedBox(height:28),Wrap(spacing:12,runSpacing:12,alignment:WrapAlignment.center,children:[_shortcut(Icons.search,'Google','https://google.com'),_shortcut(Icons.play_circle_outline,'YouTube','https://youtube.com'),_shortcut(Icons.newspaper,'الأخبار','https://news.google.com'),_shortcut(Icons.shopping_bag_outlined,'المتاجر','https://www.google.com/search?q=متاجر')]),const SizedBox(height:28),if(bookmarks.isNotEmpty)Align(alignment:Alignment.centerRight,child:Text('المفضلة',style:Theme.of(context).textTheme.titleMedium)),...bookmarks.take(5).map((b)=>ListTile(leading:const Icon(Icons.star_outline),title:Text(b['title']??'',maxLines:1),subtitle:Text(b['url']??'',maxLines:1,textDirection:TextDirection.ltr),onTap:()=>_navigate(b['url'])))])));
  Widget _shortcut(IconData icon,String name,String url)=>InkWell(onTap:()=>_navigate(url),borderRadius:BorderRadius.circular(18),child:Container(width:88,padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(18)),child:Column(children:[Icon(icon,size:27,color:accent),const SizedBox(height:7),Text(name,style:const TextStyle(fontSize:12))])));
  @override
  Widget build(BuildContext context){
    if(tabs.isEmpty)return const Scaffold(body:Center(child:CircularProgressIndicator()));
    final addressWidget=_addressBar();
    return Scaffold(resizeToAvoidBottomInset:true,body:SafeArea(child:Column(children:[if(!bottomAddress)addressWidget,Expanded(child:Stack(children:[if(current!.url.isEmpty) _homePage() else ...tabs.asMap().entries.map((e)=>Offstage(offstage:e.key!=active,child:WebViewWidget(controller:e.value.controller))),if(showFind)Positioned(top:8,left:12,right:12,child:Material(elevation:4,borderRadius:BorderRadius.circular(16),child:Row(children:[Expanded(child:TextField(controller:findText,autofocus:true,decoration:const InputDecoration(hintText:'بحث في الصفحة',contentPadding:EdgeInsets.symmetric(horizontal:12),border:InputBorder.none),onSubmitted:(_)=>_find())),IconButton(onPressed:()=>current?.controller.runJavaScript("window.find(${_js(findText.text)},false,false,true)"),icon:const Icon(Icons.arrow_downward)),IconButton(onPressed:()=>setState(()=>showFind=false),icon:const Icon(Icons.close))])))])),if(bottomAddress)addressWidget,_bottomBar()])));
  }
  @override
  void dispose(){address.dispose();findText.dispose();super.dispose();}
}

class TabsPage extends StatelessWidget {
  const TabsPage({super.key,required this.tabs,required this.active,required this.onSelect,required this.onClose,required this.onNew,required this.onPrivate});
  final List<BrowserTab> tabs; final int active; final ValueChanged<int> onSelect; final ValueChanged<int> onClose; final VoidCallback onNew,onPrivate;
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text('علامات التبويب (${tabs.length})'),actions:[PopupMenuButton<String>(onSelected:(v){if(v=='private')onPrivate();if(v=='close')for(var i=tabs.length-1;i>=0;i--)onClose(i);},itemBuilder:(_)=>const [PopupMenuItem(value:'private',child:Text('تبويب سري جديد')),PopupMenuItem(value:'close',child:Text('إغلاق الكل'))])]),body:GridView.builder(padding:const EdgeInsets.all(12),gridDelegate:const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:2,childAspectRatio:.85,crossAxisSpacing:12,mainAxisSpacing:12),itemCount:tabs.length,itemBuilder:(ctx,i){final t=tabs[i];return Card(color:i==active?Theme.of(context).colorScheme.secondaryContainer:null,child:InkWell(onTap:()=>onSelect(i),child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[Icon(t.private?Icons.visibility_off:Icons.public,size:18),const Spacer(),IconButton(onPressed:()=>onClose(i),icon:const Icon(Icons.close))]),const Spacer(),Text(t.title,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.bold)),const SizedBox(height:6),Text(t.url,maxLines:2,overflow:TextOverflow.ellipsis,textDirection:TextDirection.ltr,style:Theme.of(context).textTheme.bodySmall)]))));}),floatingActionButton:FloatingActionButton.extended(onPressed:onNew,icon:const Icon(Icons.add),label:const Text('تبويب جديد')));
}

class SavedListPage extends StatefulWidget {
  const SavedListPage({super.key,required this.title,required this.items,required this.onOpen,required this.onDelete,this.onAdd});
  final String title; final List<Map<String,String>> items; final ValueChanged<String> onOpen; final ValueChanged<int> onDelete; final VoidCallback? onAdd;
  @override State<SavedListPage> createState()=>_SavedListPageState();
}
class _SavedListPageState extends State<SavedListPage>{String query='';@override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(widget.title),actions:[if(widget.onAdd!=null)IconButton(onPressed:widget.onAdd,icon:const Icon(Icons.add))]),body:Column(children:[Padding(padding:const EdgeInsets.all(12),child:TextField(decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'بحث',border:OutlineInputBorder()),onChanged:(v)=>setState(()=>query=v))),Expanded(child:ListView.builder(itemCount:widget.items.length,itemBuilder:(ctx,i){final b=widget.items[i];if(!('${b['title']} ${b['url']}').toLowerCase().contains(query.toLowerCase()))return const SizedBox.shrink();return ListTile(leading:const Icon(Icons.public),title:Text(b['title']??'',maxLines:1),subtitle:Text(b['url']??'',maxLines:1,textDirection:TextDirection.ltr),onTap:()=>widget.onOpen(b['url']??''),trailing:IconButton(icon:const Icon(Icons.delete_outline),onPressed:(){widget.onDelete(i);setState((){});}));}),)]));}
class SimpleListPage extends StatelessWidget{const SimpleListPage({super.key,required this.title,required this.items,required this.onOpen,required this.onDelete});final String title;final List<String> items;final ValueChanged<String> onOpen;final ValueChanged<int> onDelete;@override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(title)),body:ListView.builder(itemCount:items.length,itemBuilder:(c,i)=>ListTile(title:Text(items[i],textDirection:TextDirection.ltr),onTap:()=>onOpen(items[i]),trailing:IconButton(onPressed:()=>onDelete(i),icon:const Icon(Icons.delete_outline)))));}
class InfoPage extends StatelessWidget{const InfoPage({super.key,required this.title,required this.message});final String title,message;@override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(title)),body:Center(child:Padding(padding:const EdgeInsets.all(24),child:Text(message,textAlign:TextAlign.center))));}

class SettingsPage extends StatefulWidget{const SettingsPage({super.key,required this.engine,required this.bottomAddress,required this.onEngine,required this.onPosition,required this.onClear,required this.onTheme,required this.dark});final String engine;final bool bottomAddress,dark;final ValueChanged<String> onEngine;final ValueChanged<bool> onPosition;final VoidCallback onClear;final ValueChanged<bool> onTheme;@override State<SettingsPage> createState()=>_SettingsPageState();}
class _SettingsPageState extends State<SettingsPage>{late String engine;late bool bottom;@override void initState(){super.initState();engine=widget.engine;bottom=widget.bottomAddress;}Widget _switch(String title,bool value,ValueChanged<bool> onChanged)=>SwitchListTile(title:Text(title),value:value,onChanged:onChanged);@override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('الإعدادات')),body:ListView(padding:const EdgeInsets.all(12),children:[const ListTile(title:Text('محرك البحث',style:TextStyle(fontWeight:FontWeight.bold))),...['Google','DuckDuckGo','Bing','Yahoo'].map((e)=>RadioListTile<String>(title:Text(e),value:e,groupValue:engine,onChanged:(v){setState(()=>engine=v!);widget.onEngine(v!);})),const Divider(),const ListTile(title:Text('موضع شريط العنوان',style:TextStyle(fontWeight:FontWeight.bold))),RadioListTile<bool>(title:const Text('أسفل الشاشة'),value:true,groupValue:bottom,onChanged:(v){setState(()=>bottom=v!);widget.onPosition(v!);}),RadioListTile<bool>(title:const Text('أعلى الشاشة'),value:false,groupValue:bottom,onChanged:(v){setState(()=>bottom=v!);widget.onPosition(v!);}),const Divider(),const ListTile(title:Text('المظهر',style:TextStyle(fontWeight:FontWeight.bold))),_switch('الوضع الداكن',widget.dark,widget.onTheme),const Divider(),const ListTile(title:Text('الخصوصية والبيانات',style:TextStyle(fontWeight:FontWeight.bold))),ListTile(leading:const Icon(Icons.delete_sweep_outlined),title:const Text('مسح سجل التصفح والمفضلة'),onTap:()=>showDialog(context:context,builder:(c)=>AlertDialog(title:const Text('مسح البيانات؟'),content:const Text('سيتم حذف السجل والمفضلة والصفحات المحفوظة.'),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('إلغاء')),FilledButton(onPressed:(){widget.onClear();Navigator.pop(c);},child:const Text('حذف'))]))),const ListTile(leading:Icon(Icons.security),title:Text('أذونات المواقع'),subtitle:Text('تُدار أذونات الموقع والكاميرا والميكروفون من إعدادات Android.'))]));}
