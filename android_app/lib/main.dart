import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'dart:io';
import 'package:image_picker/image_picker.dart';
import 'personal_ai/personal_ai_page.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BaluApp());
}

class BaluApp extends StatelessWidget {
  const BaluApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Balu Smart AI',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFB94BFF), brightness: Brightness.dark),
      useMaterial3: true,
      scaffoldBackgroundColor: const Color(0xFF180A35),
      cardTheme: CardThemeData(
        color: const Color(0xFF29113F),
        elevation: 3,
        shadowColor: Colors.black54,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        margin: const EdgeInsets.symmetric(vertical: 7),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF0B171B),
        foregroundColor: Color(0xFFF3FAFC),
        centerTitle: false,
        elevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF142126),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(15), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(15), borderSide: const BorderSide(color: Color(0xFF294047))),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(15), borderSide: const BorderSide(color: Color(0xFF00D7E8), width: 1.5)),
      ),
    ),
    home: const MainPage(),
  );
}

class MainPage extends StatefulWidget {
  const MainPage({super.key});
  @override
  State<MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> {
  int tab = 0;
  bool loading = true;
  Timer? _clock;
  DateTime _now = DateTime.now();
  String? _profilePath;
  final ImagePicker _picker = ImagePicker();
  final Map<String, List<Map<String, dynamic>>> data = {
    'money': [], 'emi': [], 'office': [], 'reminders': [], 'repayments': []
  };
  final roster = TextEditingController();
  List<Map<String, dynamic>> nativeAlerts = [];
  // Default is sender-only; urgent/full reading is user-selectable.
  String whatsappMode = 'sender';
  bool urgentVoice = true;
  bool groupSummary = true;
  bool earphoneOnly = false;
  bool lowBatteryVoice = true;
  int lowBatteryThreshold = 20;
  bool highBatteryVoice = true;
  int highBatteryThreshold = 90;
  int missedCallDelayMinutes = 5;
  String voiceStyle = 'friendly_male';
  final priorityContacts = TextEditingController();
  final urgentWords = TextEditingController(text: 'urgent, emergency, immediate, call me, அவசரம், உடனே, முக்கியம்');
  static const MethodChannel _alertChannel = MethodChannel('com.balumass.smart/alerts');

  @override
  void initState() { super.initState(); _clock = Timer.periodic(const Duration(seconds: 1), (_) { if (mounted) setState(() => _now = DateTime.now()); }); _load(); }
  @override
  void dispose() { _clock?.cancel(); roster.dispose(); priorityContacts.dispose(); urgentWords.dispose(); super.dispose(); }

  Future<void> _chooseProfile() async {
    final image = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 85, maxWidth: 900);
    if (image == null) return;
    final p = await SharedPreferences.getInstance();
    await p.setString('balu_profile_photo', image.path);
    if (mounted) setState(() => _profilePath = image.path);
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('balu_smart_data_v2') ?? p.getString('balu_smart_data');
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        for (final k in data.keys) {
          final list = decoded[k];
          if (list is List) data[k] = list.map((e) { final item = Map<String,dynamic>.from(e as Map); if (k == 'money' && item['principal'] == null) { item['principal'] = _n(item['amount']); item['repaid'] = 0.0; item['type'] = item['type'] ?? 'கொடுத்த கடன்'; item['date'] = item['date'] ?? DateTime.now().toIso8601String(); } if (k == 'emi' && item['due'] == null) { item['due'] = item['date'] ?? DateTime.now().toIso8601String(); item['paid'] = false; } return item; }).toList();
        }
      } catch (_) {}
    }
    _profilePath = p.getString('balu_profile_photo');
    whatsappMode = p.getString('balu_whatsapp_mode') ?? 'sender';
    if (whatsappMode == 'smart') whatsappMode = 'sender';
    urgentVoice = p.getBool('balu_urgent_voice') ?? true;
    groupSummary = p.getBool('balu_group_summary') ?? true;
    earphoneOnly = p.getBool('balu_earphone_only') ?? false;
    lowBatteryVoice = p.getBool('balu_low_battery_voice') ?? true;
    lowBatteryThreshold = (p.getInt('balu_low_battery_threshold') ?? 20).clamp(1, 100).toInt();
    highBatteryVoice = p.getBool('balu_high_battery_voice') ?? true;
    highBatteryThreshold = (p.getInt('balu_high_battery_threshold') ?? 90).clamp(1, 100).toInt();
    final savedDelay = p.getInt('balu_missed_call_delay') ?? 5;
    missedCallDelayMinutes = [1, 5, 10].contains(savedDelay) ? savedDelay : 5;
    voiceStyle = p.getString('balu_voice_style') ?? 'friendly_male';
    priorityContacts.text = p.getString('balu_priority_contacts') ?? '';
    urgentWords.text = p.getString('balu_urgent_words') ?? urgentWords.text;
    await _loadNativeAlerts();
    await _syncEmiAlerts();
    if (mounted) setState(() => loading = false);
  }

  Future<void> _syncEmiAlerts() async {
    final items = data['emi']!.map((e) => <String, dynamic>{
      'name': e['name'] ?? 'EMI',
      'due': (DateTime.tryParse(e['due'] ?? '') ?? DateTime(1970)).millisecondsSinceEpoch,
      'paid': e['paid'] == true,
    }).toList();
    try { await _alertChannel.invokeMethod('scheduleEmiAlerts', {'items': items}); } catch (_) {}
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('balu_smart_data_v2', jsonEncode(data));
    await _syncEmiAlerts();
    if (mounted) setState(() {});
  }

  double _n(dynamic v) => double.tryParse('$v') ?? 0;
  String _rs(dynamic v) => '₹' + _n(v).toStringAsFixed(2);
  String _date(dynamic v) {
    final d = DateTime.tryParse('$v');
    if (d == null) return '-';
    return d.day.toString().padLeft(2,'0') + '/' + d.month.toString().padLeft(2,'0') + '/' + d.year.toString();
  }
  int _days(dynamic v) {
    final d = DateTime.tryParse('$v');
    if (d == null) return 9999;
    return DateTime(d.year,d.month,d.day).difference(DateTime.now()).inDays;
  }
  Future<DateTime?> _pick(DateTime initial) => showDatePicker(
    context: context, initialDate: initial, firstDate: DateTime(2000), lastDate: DateTime(2100));

  Future<void> _addMoney() async {
    String type = 'கொடுத்த கடன்';
    final name = TextEditingController(), principal = TextEditingController(), rate = TextEditingController();
    DateTime start = DateTime.now();
    await showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, refresh) => AlertDialog(
      title: const Text('புதிய பண பதிவு'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<String>(value:type, decoration:const InputDecoration(labelText:'வகை'), items:const [
          DropdownMenuItem(value:'கொடுத்த கடன்',child:Text('கொடுத்த கடன்')),
          DropdownMenuItem(value:'வாங்கிய கடன்',child:Text('வாங்கிய கடன்')),
          DropdownMenuItem(value:'Gold Loan',child:Text('Gold Loan')),
        ], onChanged:(v)=>refresh(()=>type=v ?? type)),
        TextField(controller:name,decoration:const InputDecoration(labelText:'பெயர் / வங்கி / விவரம்')),
        TextField(controller:principal,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'முதல்தொகை ₹')),
        if(type=='Gold Loan') TextField(controller:rate,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'வருட வட்டி %')),
        ListTile(contentPadding:EdgeInsets.zero,title:Text('தொடக்க தேதி: '+_date(start.toIso8601String())),trailing:const Icon(Icons.calendar_month),onTap:()async{final d=await _pick(start);if(d!=null)refresh(()=>start=d);}),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),FilledButton(onPressed:()async{
        if(name.text.trim().isEmpty || _n(principal.text)<=0){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('பெயர் மற்றும் சரியான தொகை உள்ளிடவும்')));return;}
        data['money']!.add({'type':type,'name':name.text.trim(),'principal':_n(principal.text),'rate':_n(rate.text),'date':start.toIso8601String(),'repaid':0.0});
        await _save(); if(ctx.mounted)Navigator.pop(ctx);
      },child:const Text('Save'))],
    )));
  }

  Future<void> _editMoney(Map<String,dynamic> item) async {
    String type=item['type'] ?? 'கொடுத்த கடன்';
    final name=TextEditingController(text:item['name'] ?? '');
    final principal=TextEditingController(text:'${item['principal'] ?? item['amount'] ?? 0}');
    final rate=TextEditingController(text:'${item['rate'] ?? 0}');
    DateTime start=DateTime.tryParse(item['date'] ?? '') ?? DateTime.now();
    await showDialog(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,refresh)=>AlertDialog(
      title:const Text('கடன் விவரங்களை Edit செய்யவும்'),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        DropdownButtonFormField<String>(value:type,decoration:const InputDecoration(labelText:'வகை'),items:const [
          DropdownMenuItem(value:'கொடுத்த கடன்',child:Text('கொடுத்த கடன்')),
          DropdownMenuItem(value:'வாங்கிய கடன்',child:Text('வாங்கிய கடன்')),
          DropdownMenuItem(value:'Gold Loan',child:Text('Gold Loan')),
        ],onChanged:(v)=>refresh(()=>type=v ?? type)),
        TextField(controller:name,decoration:const InputDecoration(labelText:'பெயர் / வங்கி')),
        TextField(controller:principal,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'முதல்தொகை ₹')),
        if(type=='Gold Loan')TextField(controller:rate,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'வருட வட்டி %')),
        ListTile(title:Text('தொடக்க தேதி: '+_date(start.toIso8601String())),trailing:const Icon(Icons.calendar_month),onTap:()async{final d=await _pick(start);if(d!=null)refresh(()=>start=d);}),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),FilledButton(onPressed:()async{
        if(name.text.trim().isEmpty||_n(principal.text)<=0)return;
        item['type']=type;item['name']=name.text.trim();item['principal']=_n(principal.text);item['rate']=_n(rate.text);item['date']=start.toIso8601String();
        item['repaid']=_n(item['repaid']).clamp(0,_n(item['principal']));
        await _save();if(ctx.mounted)Navigator.pop(ctx);
      },child:const Text('Save Changes'))],
    )));
  }

  Future<void> _repay(Map<String,dynamic> item) async {
    final c=TextEditingController();
    await showDialog(context:context,builder:(ctx)=>AlertDialog(title:Text(item['name']+' – Repayment'),content:TextField(controller:c,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'செலுத்திய தொகை ₹')),actions:[
      TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),
      FilledButton(onPressed:()async{final amount=_n(c.text);final left=_n(item['principal'])-_n(item['repaid']);if(amount<=0||amount>left){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('தொகையை சரிபார்க்கவும்')));return;}item['repaid']=_n(item['repaid'])+amount;data['repayments']!.add({'name':item['name'],'amount':amount,'date':DateTime.now().toIso8601String()});await _save();if(ctx.mounted)Navigator.pop(ctx);},child:const Text('Save repayment'))
    ]));
  }

  Future<void> _addEmi() async {
    final name=TextEditingController(), amount=TextEditingController(), note=TextEditingController();
    DateTime due=DateTime.now().add(const Duration(days:30));
    await showDialog(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,refresh)=>AlertDialog(title:const Text('EMI / Bill சேர்க்கவும்'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      TextField(controller:name,decoration:const InputDecoration(labelText:'Loan / Bill பெயர்')),
      TextField(controller:amount,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'தொகை ₹')),
      TextField(controller:note,decoration:const InputDecoration(labelText:'குறிப்பு')),
      ListTile(title:Text('Due Date: '+_date(due.toIso8601String())),trailing:const Icon(Icons.calendar_month),onTap:()async{final d=await _pick(due);if(d!=null)refresh(()=>due=d);}),
    ])),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),FilledButton(onPressed:()async{if(name.text.trim().isEmpty||_n(amount.text)<=0)return;data['emi']!.add({'name':name.text.trim(),'amount':_n(amount.text),'note':note.text,'due':due.toIso8601String(),'paid':false});await _save();if(ctx.mounted)Navigator.pop(ctx);},child:const Text('Save'))])));
  }

  Future<void> _editEmi(Map<String,dynamic> item) async {
    final name=TextEditingController(text:item['name'] ?? '');
    final amount=TextEditingController(text:'${item['amount'] ?? 0}');
    final note=TextEditingController(text:item['note'] ?? '');
    DateTime due=DateTime.tryParse(item['due'] ?? '') ?? DateTime.now();
    await showDialog(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,refresh)=>AlertDialog(
      title:const Text('EMI / Bill Edit'),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:name,decoration:const InputDecoration(labelText:'Loan / Bill பெயர்')),
        TextField(controller:amount,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'தொகை ₹')),
        TextField(controller:note,decoration:const InputDecoration(labelText:'குறிப்பு')),
        ListTile(title:Text('Due Date: '+_date(due.toIso8601String())),trailing:const Icon(Icons.calendar_month),onTap:()async{final d=await _pick(due);if(d!=null)refresh(()=>due=d);}),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),FilledButton(onPressed:()async{
        if(name.text.trim().isEmpty||_n(amount.text)<=0)return;
        item['name']=name.text.trim();item['amount']=_n(amount.text);item['note']=note.text;item['due']=due.toIso8601String();
        await _save();if(ctx.mounted)Navigator.pop(ctx);
      },child:const Text('Save Changes'))],
    )));
  }

  Future<void> _addReminder() async {
    final title=TextEditingController(), detail=TextEditingController();
    DateTime when=DateTime.now().add(const Duration(days:1));
    TimeOfDay at=TimeOfDay.now();
    await showDialog(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,refresh)=>AlertDialog(title:const Text('புதிய Reminder'),content:Column(mainAxisSize:MainAxisSize.min,children:[
      TextField(controller:title,decoration:const InputDecoration(labelText:'Reminder')),
      TextField(controller:detail,decoration:const InputDecoration(labelText:'விவரம்')),
      ListTile(title:Text('Date: '+_date(when.toIso8601String())),trailing:const Icon(Icons.calendar_month),onTap:()async{final d=await _pick(when);if(d!=null)refresh(()=>when=d);}),
      ListTile(title:Text('Time: '+at.format(ctx)),trailing:const Icon(Icons.access_time),onTap:()async{final t=await showTimePicker(context:ctx,initialTime:at);if(t!=null)refresh(()=>at=t);}),
    ]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),FilledButton(onPressed:()async{if(title.text.trim().isEmpty)return;final scheduled=DateTime(when.year,when.month,when.day,at.hour,at.minute);if(scheduled.isBefore(DateTime.now())){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('எதிர்கால தேதி மற்றும் நேரத்தைத் தேர்வு செய்யவும்')));return;}final reminderId=DateTime.now().microsecondsSinceEpoch;try{await _alertChannel.invokeMethod('scheduleReminder',{'id':reminderId,'title':title.text.trim(),'detail':detail.text,'time':scheduled.millisecondsSinceEpoch});}on PlatformException catch(e){if(e.code=='ALARM_PERMISSION'){try{await _alertChannel.invokeMethod('openExactAlarmSettings');}catch(_){}if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Exact alarm permission ON செய்து Reminder-ஐ மீண்டும் Save செய்யவும்.')));}else if(mounted){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.message??'Reminder schedule செய்ய முடியவில்லை')));}return;}data['reminders']!.add({'id':reminderId,'title':title.text.trim(),'detail':detail.text,'date':scheduled.toIso8601String(),'done':false});await _save();if(ctx.mounted)Navigator.pop(ctx);},child:const Text('Save'))])));
  }

  Future<void> _openAlertAccess() async {
    try { await _alertChannel.invokeMethod('openAccess'); }
    on PlatformException {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Android Notification Access settings திறக்க முடியவில்லை')));
    }
  }
  Future<void> _listenWhatsAppReply() async {
    try {
      final pending = await _alertChannel.invokeMethod<String>('getPendingWhatsApp') ?? '';
      if (pending.trim().isEmpty) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('புதிய WhatsApp மெசேஜ் நிலுவையில் இல்லை')));
        return;
      }
      final reply = (await _alertChannel.invokeMethod<String>('listenForWhatsAppReply') ?? '').toLowerCase();
      const yesWords = ['சொல்லு', 'சொல்லுங்கள்', 'படி', 'படிக்க', 'ஆமாம்', 'ஆம்', 'ok', 'okay', 'yes'];
      const noWords = ['வேண்டாம்', 'பிறகு', 'நிறுத்து', 'இல்லை', 'no'];
      if (yesWords.any(reply.contains)) {
        await _alertChannel.invokeMethod('readPendingWhatsApp');
      } else if (noWords.any(reply.contains)) {
        await _alertChannel.invokeMethod('dismissPendingWhatsApp');
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('சரி, மெசேஜ் படிக்கப்படவில்லை.')));
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('“சொல்லு” அல்லது “வேண்டாம்” என்று தெளிவாகச் சொல்லுங்கள்.')));
      }
    } on PlatformException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message ?? 'Voice recognition கிடைக்கவில்லை')));
    }
  }

  Future<void> _loadNativeAlerts() async {
    try {
      final raw = await _alertChannel.invokeMethod<String>('getEvents');
      final list = jsonDecode(raw ?? '[]') as List;
      nativeAlerts = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) { nativeAlerts = []; }
  }

  Future<void> _refreshNativeAlerts() async {
    await _loadNativeAlerts();
    if (mounted) setState(() {});
  }

  Future<void> _saveRoster() async {
    if(roster.text.trim().isEmpty)return;
    data['office']!.add({'text':roster.text.trim(),'date':DateTime.now().toIso8601String()});
    roster.clear(); await _save();
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Roster saved. Names and shifts must be verified manually.')));
  }

  Future<void> _backup() async {
    final value=jsonEncode({'app':'Balu Mass Smart AI','version':2,'data':data});
    await Clipboard.setData(ClipboardData(text:value));
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Backup JSON copied. Notes-ல் பாதுகாப்பாக சேமிக்கவும்.')));
  }
  Future<void> _restore() async {
    final c=TextEditingController();
    await showDialog(context:context,builder:(ctx)=>AlertDialog(title:const Text('Backup Restore'),content:TextField(controller:c,maxLines:6,decoration:const InputDecoration(hintText:'Backup JSON paste செய்யவும்')),actions:[
      TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),
      FilledButton(onPressed:()async{try{final root=jsonDecode(c.text) as Map<String,dynamic>;final saved=Map<String,dynamic>.from(root['data'] as Map);for(final k in data.keys){if(saved[k] is List)data[k]= (saved[k] as List).map((e)=>Map<String,dynamic>.from(e as Map)).toList();}await _save();if(ctx.mounted)Navigator.pop(ctx);}catch(_){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Backup JSON சரியில்லை')));}},child:const Text('Restore'))
    ]));
  }

  double get _lent => data['money']!.where((e)=>e['type']=='கொடுத்த கடன்').fold(0.0,(s,e)=>s+_n(e['principal'])-_n(e['repaid']));
  double get _borrowed => data['money']!.where((e)=>e['type']=='வாங்கிய கடன்').fold(0.0,(s,e)=>s+_n(e['principal'])-_n(e['repaid']));
  double _interest(Map<String,dynamic> e) {
    final d=DateTime.tryParse(e['date'] ?? '') ?? DateTime.now();
    final days=DateTime.now().difference(d).inDays.clamp(0,999999);
    return _n(e['principal'])*_n(e['rate'])*days/(100*365);
  }

  @override
  Widget build(BuildContext context) {
    final pages=[_home(),_money(),_emi(),_office(),_alerts(),const PersonalAiPage()];
    return Scaffold(
      appBar:AppBar(title:const Text('✦ Balu Smart AI'),actions:[PopupMenuButton<String>(onSelected:(v)=>v=='backup'?_backup():_restore(),itemBuilder:(_)=>const [PopupMenuItem(value:'backup',child:Text('Backup – Copy JSON')),PopupMenuItem(value:'restore',child:Text('Restore JSON'))])]),
      body:loading?const Center(child:CircularProgressIndicator()):pages[tab],
      bottomNavigationBar:NavigationBar(
        backgroundColor: const Color(0xFF1C0B35),
        indicatorColor: const Color(0xFF7A218D),
        height: 76,
        selectedIndex:tab,onDestinationSelected:(v)=>setState(()=>tab=v),destinations:const [
        NavigationDestination(icon:Icon(Icons.home),label:'Home'),
        NavigationDestination(icon:Icon(Icons.account_balance_wallet),label:'Money'),
        NavigationDestination(icon:Icon(Icons.calendar_month),label:'EMI'),
        NavigationDestination(icon:Icon(Icons.business),label:'Office'),
        NavigationDestination(icon:Icon(Icons.notifications),label:'Alerts'),
        NavigationDestination(icon:Icon(Icons.psychology_alt_rounded),label:'Personal AI'),
      ]),
    );
  }

  Widget _stat(String title,String value,IconData icon)=>Card(
    child:Container(
      constraints: const BoxConstraints(minHeight: 118),
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(begin: Alignment.topLeft,end: Alignment.bottomRight,colors:[Color(0xFF19343B),Color(0xFF122126)]),
      ),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.center,children:[
        Icon(icon,color:const Color(0xFF00D7E8),size:27),
        const SizedBox(height:12),
        Text(title,style:const TextStyle(fontSize:13,color:Color(0xFFB9C9CD))),
        const SizedBox(height:3),
        Text(value,style:const TextStyle(fontWeight:FontWeight.w800,fontSize:20,color:Colors.white)),
      ]),
    ),
  );
  Widget _featureTile(String title, String subtitle, IconData icon, int destination, {Color accent = const Color(0xFFFFC857)}) {
    return InkWell(
      borderRadius: BorderRadius.circular(21),
      onTap: () => setState(() => tab = destination),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 15),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(21),
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF54206F), Color(0xFF21113F), Color(0xFF35104E)]),
          border: Border.all(color: const Color(0xFFDB72FF).withOpacity(.72), width: 1.1),
          boxShadow: [BoxShadow(color: const Color(0xFFB82CFF).withOpacity(.13), blurRadius: 13, spreadRadius: 1)],
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, color: accent, size: 31), const SizedBox(height: 9),
          Text(title, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
          const SizedBox(height: 3),
          Text(subtitle, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFE7C9F5), fontSize: 10.5)),
        ]),
      ),
    );
  }

  Widget _model2Tile(String title, String subtitle, IconData icon, int destination, Color accent) {
    return InkWell(
      borderRadius: BorderRadius.circular(17),
      onTap: () => setState(() => tab = destination),
      child: Container(
        constraints: const BoxConstraints(minHeight: 88),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(17),
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xCC542078), Color(0xDD21103E)]),
          border: Border.all(color: const Color(0xFFCB7BFF).withOpacity(.65)),
          boxShadow: [BoxShadow(color: accent.withOpacity(.13), blurRadius: 10)],
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, color: accent, size: 25),
          const SizedBox(height: 5),
          Text(title, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11.5)),
          Text(subtitle, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFE8D5F4), fontSize: 9)),
        ]),
      ),
    );
  }

  Widget _home() {
    final now = _now;
    final dateText = now.day.toString().padLeft(2,'0')+'/'+now.month.toString().padLeft(2,'0')+'/'+now.year.toString();
    final timeText = now.hour.toString().padLeft(2,'0')+':'+now.minute.toString().padLeft(2,'0')+':'+now.second.toString();
    final pendingEmi = data['emi']!.where((e)=>e['paid']!=true).toList()..sort((a,b)=>(DateTime.tryParse(a['due']??'')??DateTime(2100)).compareTo(DateTime.tryParse(b['due']??'')??DateTime(2100)));
    final pendingReminders = data['reminders']!.where((e)=>e['done']!=true).toList()..sort((a,b)=>(DateTime.tryParse(a['date']??'')??DateTime(2100)).compareTo(DateTime.tryParse(b['date']??'')??DateTime(2100)));
    final emi = pendingEmi.isEmpty ? null : pendingEmi.first;
    final reminder = pendingReminders.isEmpty ? null : pendingReminders.first;
    return Stack(fit:StackFit.expand,children:[
      Image.asset('assets/chennai_metro_bg.jpg',fit:BoxFit.cover),
      Container(decoration:const BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[Color(0xC9080824),Color(0x99130A35),Color(0xE51B073D)]))),
      ListView(padding:const EdgeInsets.fromLTRB(13,8,13,20),children:[
        Row(children:[
          const Icon(Icons.menu_rounded,color:Colors.white,size:25),
          const SizedBox(width:12),
          const Text('👑',style:TextStyle(fontSize:23)),
          const SizedBox(width:6),
          const Expanded(child:Text('Balu Mass Smart AI',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900,color:Colors.white))),
          IconButton(onPressed:()=>setState(()=>tab=4),icon:const Icon(Icons.notifications,color:Color(0xFFFFD45C),size:27)),
        ]),
        const SizedBox(height:5),
        Row(children:[
          InkWell(onTap:_chooseProfile,borderRadius:BorderRadius.circular(40),child:Container(width:62,height:62,decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:const Color(0xFFFFD76B),width:2.5),color:const Color(0xFF302052)),child:ClipOval(child:_profilePath!=null&&File(_profilePath!).existsSync()?Image.file(File(_profilePath!),fit:BoxFit.cover):const Icon(Icons.add_a_photo_rounded,color:Colors.white,size:25)))),
          const SizedBox(width:12),
          const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('வணக்கம் Boss!',style:TextStyle(fontSize:20,fontWeight:FontWeight.w900,color:Colors.white)),
            Text('Smart AI Assistant',style:TextStyle(fontSize:12,color:Color(0xFFE9DDF5))),
          ])),
        ]),
        const SizedBox(height:150),
        Container(padding:const EdgeInsets.symmetric(horizontal:12,vertical:11),decoration:BoxDecoration(borderRadius:BorderRadius.circular(18),gradient:const LinearGradient(colors:[Color(0xCC542078),Color(0xDD241044)]),border:Border.all(color:const Color(0xFFD58BFF),width:1.2),boxShadow:[BoxShadow(color:const Color(0xFFB84BFF).withOpacity(.2),blurRadius:13)]),child:Row(children:[
          const Icon(Icons.calendar_month_rounded,color:Color(0xFF83E9FF),size:25),
          const SizedBox(width:8),
          Expanded(child:Text(dateText,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w700,fontSize:11))),
          Container(width:1,height:34,color:Colors.white38),
          const SizedBox(width:9),
          Text(timeText,style:const TextStyle(color:Colors.white,fontSize:19,fontWeight:FontWeight.w900)),
          const SizedBox(width:10),
          const Icon(Icons.cloud_outlined,color:Color(0xFFFFD45C),size:23),
          const SizedBox(width:4),
          const Text('Chennai',style:TextStyle(color:Colors.white,fontSize:10,fontWeight:FontWeight.w700)),
        ])),
        const SizedBox(height:10),
        Row(children:[
          Expanded(child:InkWell(onTap:()=>setState(()=>tab=2),borderRadius:BorderRadius.circular(17),child:Container(height:78,padding:const EdgeInsets.all(10),decoration:BoxDecoration(borderRadius:BorderRadius.circular(17),color:const Color(0xCC39165C),border:Border.all(color:Colors.white30)),child:Row(children:[const Icon(Icons.savings_rounded,color:Color(0xFFFFD43B),size:25),const SizedBox(width:7),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.center,children:[const Text('Upcoming EMI',style:TextStyle(color:Colors.white,fontSize:11,fontWeight:FontWeight.w800)),Text(emi==null?'No pending EMI':_rs(emi['amount']),style:const TextStyle(color:Color(0xFFFFDF62),fontSize:13,fontWeight:FontWeight.w900)),Text(emi==null?'':_date(emi['due']),style:const TextStyle(color:Colors.white70,fontSize:9))]))])))),
          const SizedBox(width:8),
          Expanded(child:InkWell(onTap:()=>setState(()=>tab=4),borderRadius:BorderRadius.circular(17),child:Container(height:78,padding:const EdgeInsets.all(10),decoration:BoxDecoration(borderRadius:BorderRadius.circular(17),color:const Color(0xCC39165C),border:Border.all(color:Colors.white30)),child:Row(children:[const Icon(Icons.notifications_active_rounded,color:Color(0xFFFF9DCD),size:25),const SizedBox(width:7),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.center,children:[const Text('Next Reminder',style:TextStyle(color:Colors.white,fontSize:11,fontWeight:FontWeight.w800)),Text(reminder==null?'No reminder':reminder['title'],maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Color(0xFFFFDF62),fontSize:11,fontWeight:FontWeight.w900)),Text(reminder==null?'':TimeOfDay.fromDateTime(DateTime.tryParse(reminder['date']??'')??now).format(context),style:const TextStyle(color:Colors.white70,fontSize:9))]))])))),
        ]),
        const SizedBox(height:10),
        GridView.count(crossAxisCount:3,shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),mainAxisSpacing:8,crossAxisSpacing:8,childAspectRatio:1.25,children:[
          _model2Tile('Money','Manager',Icons.account_balance_wallet_rounded,1,const Color(0xFFFFD43B)),
          _model2Tile('EMI & Bills','Due dates',Icons.event_note_rounded,2,const Color(0xFFFF80D5)),
          _model2Tile('Reports','Overview',Icons.bar_chart_rounded,1,const Color(0xFF73E5FF)),
          _model2Tile('Settings','Preferences',Icons.settings_rounded,4,const Color(0xFF7DEBFF)),
          _model2Tile('Alerts','WhatsApp & Calls',Icons.notifications_active_rounded,4,const Color(0xFFFFB65C)),
          _model2Tile('More','Office & Roster',Icons.apps_rounded,3,const Color(0xFFB7A0FF)),
          _model2Tile('Personal AI','Bills & due dates',Icons.psychology_alt_rounded,5,const Color(0xFF80DEEA)),
        ]),
      ]),
    ]);
  }

  Widget _summaryValue(String label, String value, IconData icon) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 5),
    child: Column(children: [
      Icon(icon, color: const Color(0xFF78DFFF), size: 22), const SizedBox(height: 4),
      Text(value, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: Colors.white)),
      Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 9, color: Color(0xFFE8D2F3))),
    ]),
  );

  Widget _money()=>ListView(padding:const EdgeInsets.all(16),children:[
    const Text('Money Management',style:TextStyle(fontSize:23,fontWeight:FontWeight.bold)),
    Row(children:[Expanded(child:_stat('கொடுத்த கடன்',_rs(_lent),Icons.call_made)),Expanded(child:_stat('வாங்கிய கடன்',_rs(_borrowed),Icons.call_received))]),
    FilledButton.icon(onPressed:_addMoney,icon:const Icon(Icons.add),label:const Text('புதிய பண பதிவு')),
    ...data['money']!.map((e){final left=(_n(e['principal'])-_n(e['repaid'])).clamp(0,double.infinity);final gold=e['type']=='Gold Loan';return Card(child:ListTile(isThreeLine:true,title:Text(e['type']+' – '+e['name']),subtitle:Text('Principal: '+_rs(e['principal'])+'\nBalance: '+_rs(left)+(gold?'\nSimple interest till today: '+_rs(_interest(e)):'')),trailing:PopupMenuButton<String>(onSelected:(v)async{if(v=='edit')await _editMoney(e);if(v=='repay')await _repay(e);if(v=='delete'){data['money']!.remove(e);await _save();}},itemBuilder:(_)=>const [PopupMenuItem(value:'edit',child:Text('Edit loan details')),PopupMenuItem(value:'repay',child:Text('Add repayment')),PopupMenuItem(value:'delete',child:Text('Delete'))])));}),
    if(data['money']!.isEmpty)const Padding(padding:EdgeInsets.all(20),child:Text('பண பதிவு இல்லை')),
    const Divider(),const Text('Repayment History',style:TextStyle(fontWeight:FontWeight.bold)),
    ...data['repayments']!.map((e)=>ListTile(dense:true,title:Text(e['name']),subtitle:Text(_date(e['date'])),trailing:Text(_rs(e['amount'])))),
  ]);

  Widget _emi()=>ListView(padding:const EdgeInsets.all(16),children:[
    const Text('EMI & Bills',style:TextStyle(fontSize:23,fontWeight:FontWeight.bold)),
    const Text('Unpaid EMI / Bill-க்கு due date-க்கு 10, 5, 3 நாட்களுக்கு முன் காலை 9 மணிக்கு Android reminder schedule செய்யப்படும். Exact alarm permission இல்லையெனில் Android inexact alarm பயன்படுத்தலாம்; battery settings காரணமாக நேரம் மாறலாம்.'),
    FilledButton.icon(onPressed:_addEmi,icon:const Icon(Icons.add),label:const Text('Add EMI / Bill')),
    ...data['emi']!.map((e){final days=_days(e['due']);final paid=e['paid']==true;final status=paid?'Paid':days<0?'Overdue':days==0?'Due today':(days<=10?'Due in '+days.toString()+' days':'Upcoming');return Card(child:ListTile(isThreeLine:true,title:Text(e['name']),subtitle:Text(_rs(e['amount'])+' • Due '+_date(e['due'])+'\n'+(e['note']??'')+' • '+status),leading:Icon(paid?Icons.check_circle:Icons.event,color:paid?Colors.green:(days<=5?Colors.orange:Colors.cyan)),trailing:PopupMenuButton<String>(onSelected:(v)async{if(v=='edit')await _editEmi(e);if(v=='toggle'){e['paid']=!paid;await _save();}if(v=='delete'){data['emi']!.remove(e);await _save();}},itemBuilder:(_)=>[const PopupMenuItem(value:'edit',child:Text('Edit EMI / Bill')),PopupMenuItem(value:'toggle',child:Text(paid?'Mark unpaid':'Mark paid')),const PopupMenuItem(value:'delete',child:Text('Delete'))])));}),
    if(data['emi']!.isEmpty)const Padding(padding:EdgeInsets.all(20),child:Text('EMI / Bill பதிவு இல்லை')),
  ]);

  Widget _office()=>ListView(padding:const EdgeInsets.all(16),children:[
    const Text('Office Management',style:TextStyle(fontSize:23,fontWeight:FontWeight.bold)),
    const Text('WhatsApp C1 / C2 roster message paste செய்து சேமிக்கவும். Auto attendance parsing and Google Sheets sync are not connected yet.'),
    const SizedBox(height:8),
    TextField(controller:roster,minLines:5,maxLines:10,decoration:const InputDecoration(border:OutlineInputBorder(),hintText:'Work Activity Planned For The Day... roster paste செய்யவும்')),
    FilledButton.icon(onPressed:_saveRoster,icon:const Icon(Icons.save),label:const Text('Save Roster')),
    const Divider(),const Text('Saved Roster History',style:TextStyle(fontWeight:FontWeight.bold)),
    ...data['office']!.reversed.map((e)=>Card(child:ExpansionTile(title:Text(_date(e['date'])),subtitle:Text((e['text'] as String).split('\n').first),children:[Padding(padding:const EdgeInsets.all(12),child:SelectableText(e['text']))]))),
  ]);

  Future<void> _saveWhatsAppSettings() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('balu_whatsapp_mode', whatsappMode);
    await p.setBool('balu_urgent_voice', urgentVoice);
    await p.setBool('balu_group_summary', groupSummary);
    await p.setBool('balu_earphone_only', earphoneOnly);
    await p.setBool('balu_low_battery_voice', lowBatteryVoice);
    await p.setInt('balu_low_battery_threshold', lowBatteryThreshold);
    await p.setBool('balu_high_battery_voice', highBatteryVoice);
    await p.setInt('balu_high_battery_threshold', highBatteryThreshold);
    await p.setInt('balu_missed_call_delay', missedCallDelayMinutes);
    await p.setString('balu_voice_style', voiceStyle);
    await p.setString('balu_priority_contacts', priorityContacts.text.trim());
    await p.setString('balu_urgent_words', urgentWords.text.trim());
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('WhatsApp Smart Settings சேமிக்கப்பட்டது')));
    }
  }

  Widget _compactSwitch(String title, String subtitle, bool value, ValueChanged<bool> onChanged) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 1),
    child: Row(children: [
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        Text(subtitle, style: const TextStyle(fontSize: 10, color: Colors.white60)),
      ])),
      Switch(value: value, onChanged: onChanged, materialTapTargetSize: MaterialTapTargetSize.shrinkWrap),
    ]),
  );

  Widget _batteryAndCallSettings() => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [Icon(Icons.battery_charging_full, color: Colors.greenAccent), SizedBox(width: 9), Expanded(child: Text('Battery & Missed Call Settings', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)))]),
        const SizedBox(height: 8),
        const Text('Battery Voice Alert வேலை செய்ய Notification Access ON இருக்க வேண்டும். கீழே உள்ள button மூலம் Android Settings திறக்கவும்.', style: TextStyle(fontSize: 11, color: Colors.amberAccent)),
        const SizedBox(height: 6),
        SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: _openAlertAccess, icon: const Icon(Icons.settings), label: const Text('Enable Notification Access'))),
        const Divider(),
        _compactSwitch('Low Battery Voice Alert', 'Alert at $lowBatteryThreshold%', lowBatteryVoice, (v) => setState(() => lowBatteryVoice = v)),
        Text('Low battery threshold: $lowBatteryThreshold%', style: const TextStyle(color: Colors.white70)),
        Slider(min: 1, max: 100, divisions: 99, value: lowBatteryThreshold.toDouble(), label: '$lowBatteryThreshold%', onChanged: (v) => setState(() => lowBatteryThreshold = v.round())),
        const Divider(),
        _compactSwitch('High / Full Battery Voice Alert', 'Alert while charging at $highBatteryThreshold%', highBatteryVoice, (v) => setState(() => highBatteryVoice = v)),
        Text('High battery threshold: $highBatteryThreshold%', style: const TextStyle(color: Colors.white70)),
        Slider(min: 1, max: 100, divisions: 99, value: highBatteryThreshold.toDouble(), label: '$highBatteryThreshold%', onChanged: (v) => setState(() => highBatteryThreshold = v.round())),
        const Divider(),
        const Text('Missed Call Reminder Delay', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        SegmentedButton<int>(
          segments: const [
            ButtonSegment<int>(value: 1, label: Text('1 min')),
            ButtonSegment<int>(value: 5, label: Text('5 min')),
            ButtonSegment<int>(value: 10, label: Text('10 min')),
          ],
          selected: {missedCallDelayMinutes},
          onSelectionChanged: (values) => setState(() => missedCallDelayMinutes = values.first),
        ),
        const SizedBox(height: 12),
        SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: _saveWhatsAppSettings, icon: const Icon(Icons.save), label: const Text('Save Battery & Call Settings'))),
      ]),
    ),
  );

  Widget _whatsAppSmartSettings() => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [Icon(Icons.psychology, color: Colors.cyan), SizedBox(width: 9), Expanded(child: Text('WhatsApp Smart Control', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)))]),
        const SizedBox(height: 8),
        const Text('எத்தனை மெசேஜ் வந்தாலும் தேவையில்லாமல் ஒவ்வொன்றாகப் பேசுவதை கட்டுப்படுத்தலாம்.'),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: whatsappMode,
          decoration: const InputDecoration(labelText: 'Voice Mode'),
          items: const [
            DropdownMenuItem(value: 'normal', child: Text('Normal – Voice வேண்டாம்')),
            DropdownMenuItem(value: 'sender', child: Text('Sender Only – யார் அனுப்பினார்கள் மட்டும்')),
            DropdownMenuItem(value: 'urgent', child: Text('Urgent Only – அவசரம் இருந்தால் முழு மெசேஜ்')),
            DropdownMenuItem(value: 'smart', child: Text('Legacy Smart – Sender Only')),
            DropdownMenuItem(value: 'summary', child: Text('Summary – Group தகவல் மட்டும்')),
            DropdownMenuItem(value: 'full', child: Text('Full Voice – எல்லா மெசேஜ்களும்')),
          ],
          onChanged: (v) => setState(() => whatsappMode = v ?? 'sender'),
        ),
        const SizedBox(height: 8),
        _compactSwitch('Urgent Message Voice', 'ON: அவசர வார்த்தை இருந்தால் மட்டும் முழு மெசேஜ் வாசிக்கும்', urgentVoice, (v) => setState(() => urgentVoice = v)),
        _compactSwitch('Group Summary Voice', 'Group மெசேஜ்களுக்கு சுருக்கமான அறிவிப்பு', groupSummary, (v) => setState(() => groupSummary = v)),
        _compactSwitch('Earphone Only', 'Earphone இணைந்திருக்கும்போது மட்டுமே Voice', earphoneOnly, (v) => setState(() => earphoneOnly = v)),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: voiceStyle,
          decoration: const InputDecoration(labelText: 'Assistant Voice Style'),
          items: const [
            DropdownMenuItem(value: 'deep_male', child: Text('1. ஆண் – Deep & Professional')),
            DropdownMenuItem(value: 'friendly_male', child: Text('2. ஆண் – Friendly & Natural')),
            DropdownMenuItem(value: 'soft_female', child: Text('3. பெண் – Soft & Natural')),
          ],
          onChanged: (v) => setState(() => voiceStyle = v ?? 'friendly_male'),
        ),
        const Padding(
          padding: EdgeInsets.only(top: 5),
          child: Text('Voice style உங்கள் மொபைலில் உள்ள Tamil TTS engine-ஐப் பொறுத்தது. Pitch / speed மாறும்; உண்மையான ஆண் அல்லது பெண் voice கிடைப்பது engine support-ஐப் பொறுத்தது.', style: TextStyle(fontSize: 11, color: Colors.white70)),
        ),
        const SizedBox(height: 8),
        TextField(controller: priorityContacts, decoration: const InputDecoration(labelText: 'Priority Contacts', hintText: 'பெயர்களை comma வைத்து எழுதவும்')),
        const SizedBox(height: 8),
        TextField(controller: urgentWords, minLines: 2, maxLines: 3, decoration: const InputDecoration(labelText: 'Urgent Keywords', hintText: 'urgent, emergency, அவசரம்')),
        const SizedBox(height: 12),
        SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: _saveWhatsAppSettings, icon: const Icon(Icons.save), label: const Text('Save Smart Settings'))),
      ]),
    ),
  );

  Widget _alertGlassCard({required Widget child, Color accent = const Color(0xFFB94BFF)}) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xCC38205B), Color(0xEE170B2D)]),
      border: Border.all(color: accent.withOpacity(.65), width: 1.2),
      boxShadow: [BoxShadow(color: accent.withOpacity(.12), blurRadius: 14)],
    ),
    child: child,
  );

  Widget _alertSwitchRow({required IconData icon, required Color color, required String title, required String subtitle, required bool value, required ValueChanged<bool> onChanged}) => _alertGlassCard(
    accent: color,
    child: Row(children: [
      Icon(icon, color: color, size: 31),
      const SizedBox(width: 14),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white)),
        const SizedBox(height: 3),
        Text(subtitle, style: const TextStyle(fontSize: 11, color: Color(0xFFDCCFEA))),
      ])),
      Switch(value: value, activeColor: const Color(0xFFD76BFF), onChanged: onChanged),
    ]),
  );

  Widget _alerts()=>ListView(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
    children: [
      Row(children: [
        const Expanded(child: Text('வணக்கம் Boss!', style: TextStyle(fontSize: 23, fontWeight: FontWeight.w900, color: Colors.white))),
        IconButton(onPressed: _openAlertAccess, icon: const Icon(Icons.notifications_active_rounded, color: Color(0xFFFFD45C), size: 28)),
      ]),
      const Text('Alert Settings', style: TextStyle(fontSize: 14, color: Color(0xFFE7D8F4))),
      const SizedBox(height: 18),
      _alertGlassCard(
        accent: const Color(0xFFD45BFF),
        child: Row(children: [
          const Icon(Icons.notifications_active_rounded, color: Color(0xFFFFD45C), size: 42),
          const SizedBox(width: 14),
          const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Alert Settings', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Colors.white)),
            Text('Manage your alerts and notifications', style: TextStyle(fontSize: 12, color: Color(0xFFE3D3F0))),
          ])),
        ]),
      ),
      _alertSwitchRow(
        icon: Icons.chat_rounded, color: const Color(0xFF45D77A),
        title: 'WhatsApp Voice Alert',
        subtitle: 'Incoming WhatsApp messages read aloud',
        value: whatsappMode != 'normal',
        onChanged: (v) => setState(() => whatsappMode = v ? 'sender' : 'normal'),
      ),
      _alertSwitchRow(
        icon: Icons.phone_callback_rounded, color: const Color(0xFFFF6C9D),
        title: 'Urgent Message Voice',
        subtitle: 'Read urgent WhatsApp messages aloud',
        value: urgentVoice,
        onChanged: (v) => setState(() => urgentVoice = v),
      ),
      _alertGlassCard(
        accent: const Color(0xFFC16BFF),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.alarm_rounded, color: Color(0xFFC98AFF), size: 32),
            SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Missed Call Alert Delay', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Colors.white)),
              Text('Remind again after', style: TextStyle(fontSize: 12, color: Color(0xFFDCCFEA))),
            ])),
          ]),
          const SizedBox(height: 12),
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment<int>(value: 1, label: Text('1 Min')),
              ButtonSegment<int>(value: 5, label: Text('5 Min')),
              ButtonSegment<int>(value: 10, label: Text('10 Min')),
            ],
            selected: {missedCallDelayMinutes},
            onSelectionChanged: (values) => setState(() => missedCallDelayMinutes = values.first),
          ),
        ]),
      ),
      _alertSwitchRow(
        icon: Icons.battery_charging_full_rounded, color: const Color(0xFF79E99A),
        title: 'Low Battery Voice Alert',
        subtitle: 'Alert when battery is below $lowBatteryThreshold%',
        value: lowBatteryVoice,
        onChanged: (v) => setState(() => lowBatteryVoice = v),
      ),
      _alertSwitchRow(
        icon: Icons.volume_up_rounded, color: const Color(0xFF55DDF5),
        title: 'High / Full Battery Voice Alert',
        subtitle: 'Alert while charging at $highBatteryThreshold%',
        value: highBatteryVoice,
        onChanged: (v) => setState(() => highBatteryVoice = v),
      ),
      _alertGlassCard(
        accent: const Color(0xFF6DDCF5),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Voice & Notification Options', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 5),
          _compactSwitch('Group Summary Voice', 'சுருக்கமான group அறிவிப்பு', groupSummary, (v) => setState(() => groupSummary = v)),
          _compactSwitch('Earphone Only', 'Earphone இணைந்திருக்கும்போது மட்டும்', earphoneOnly, (v) => setState(() => earphoneOnly = v)),
          const SizedBox(height: 6),
          Text('Low battery threshold: $lowBatteryThreshold%', style: const TextStyle(fontSize: 12, color: Colors.white70)),
          Slider(min: 1, max: 100, divisions: 99, value: lowBatteryThreshold.toDouble(), label: '$lowBatteryThreshold%', onChanged: (v) => setState(() => lowBatteryThreshold = v.round())),
          Text('High battery threshold: $highBatteryThreshold%', style: const TextStyle(fontSize: 12, color: Colors.white70)),
          Slider(min: 1, max: 100, divisions: 99, value: highBatteryThreshold.toDouble(), label: '$highBatteryThreshold%', onChanged: (v) => setState(() => highBatteryThreshold = v.round())),
          SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: _openAlertAccess, icon: const Icon(Icons.settings), label: const Text('Enable Notification Access'))),
          SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: _saveWhatsAppSettings, icon: const Icon(Icons.save), label: const Text('Save Alert Settings'))),
        ]),
      ),
      _alertGlassCard(
        accent: const Color(0xFFB94BFF),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('WhatsApp Smart Control', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: whatsappMode,
            decoration: const InputDecoration(labelText: 'Voice Mode'),
            items: const [
              DropdownMenuItem(value: 'normal', child: Text('Normal – Voice வேண்டாம்')),
              DropdownMenuItem(value: 'sender', child: Text('Sender Only – யார் அனுப்பினார்கள் மட்டும்')),
              DropdownMenuItem(value: 'urgent', child: Text('Urgent Only – அவசரம் இருந்தால் முழு மெசேஜ்')),
              DropdownMenuItem(value: 'summary', child: Text('Summary – Group தகவல் மட்டும்')),
              DropdownMenuItem(value: 'full', child: Text('Full Voice – எல்லா மெசேஜ்களும்')),
            ],
            onChanged: (v) => setState(() => whatsappMode = v ?? 'sender'),
          ),
          const SizedBox(height: 8),
          _compactSwitch('Priority / Urgent Voice', 'அவசர வார்த்தை இருந்தால் முழு மெசேஜ் வாசிக்கும்', urgentVoice, (v) => setState(() => urgentVoice = v)),
          DropdownButtonFormField<String>(
            value: voiceStyle,
            decoration: const InputDecoration(labelText: 'Assistant Voice Style'),
            items: const [
              DropdownMenuItem(value: 'deep_male', child: Text('ஆண் – Deep & Professional')),
              DropdownMenuItem(value: 'friendly_male', child: Text('ஆண் – Friendly & Natural')),
              DropdownMenuItem(value: 'soft_female', child: Text('பெண் – Soft & Natural')),
            ],
            onChanged: (v) => setState(() => voiceStyle = v ?? 'friendly_male'),
          ),
          const SizedBox(height: 8),
          TextField(controller: priorityContacts, decoration: const InputDecoration(labelText: 'Priority Contacts', hintText: 'பெயர்களை comma வைத்து எழுதவும்')),
          const SizedBox(height: 8),
          TextField(controller: urgentWords, minLines: 2, maxLines: 3, decoration: const InputDecoration(labelText: 'Urgent Keywords')),
          const SizedBox(height: 8),
          SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: _saveWhatsAppSettings, icon: const Icon(Icons.save), label: const Text('Save Smart Settings'))),
        ]),
      ),
      _alertGlassCard(
        accent: const Color(0xFF55DDF5),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Missed Call & WhatsApp Access', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          const Text('Notification Access ON செய்தால் WhatsApp notification preview-ஐ ஆப் கண்டறியும். Voice reply manual-ஆக மட்டுமே தொடங்கும்.', style: TextStyle(fontSize: 12, color: Colors.white70)),
          const SizedBox(height: 8),
          SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: _openAlertAccess, icon: const Icon(Icons.settings), label: const Text('Enable Notification Access'))),
          SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: _listenWhatsAppReply, icon: const Icon(Icons.mic), label: const Text('Pending Message-ஐ கேட்க Mic அழுத்தவும்'))),
        ]),
      ),
      const SizedBox(height: 8),
      const Text('Reminders', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
      FilledButton.icon(onPressed: _addReminder, icon: const Icon(Icons.add_alarm), label: const Text('Add Reminder')),
      ...data['reminders']!.map((e) => Card(child: CheckboxListTile(
        value: e['done'] == true,
        title: Text(e['title']),
        subtitle: Text(_date(e['date']) + ' • ' + (DateTime.tryParse(e['date'] ?? '') == null ? '' : TimeOfDay.fromDateTime(DateTime.parse(e['date'])).format(context)) + ' • ' + (e['detail'] ?? '')),
        onChanged: (v) async { e['done'] = v ?? false; await _save(); },
      ))),
      if (data['reminders']!.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('Reminder இல்லை')),
      const Divider(),
      const Text('Upcoming EMI Alerts', style: TextStyle(fontWeight: FontWeight.bold)),
      ...data['emi']!.where((e) => e['paid'] != true && _days(e['due']) <= 10).map((e) => ListTile(
        leading: const Icon(Icons.warning_amber, color: Colors.orange),
        title: Text(e['name']),
        subtitle: Text(_days(e['due']).toString() + ' days • ' + _date(e['due'])),
        trailing: Text(_rs(e['amount'])),
      )),
    ],
  );
}