import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api_client.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';
import '../widgets/study_ui.dart';

class ProjectWriter extends StatefulWidget {
  const ProjectWriter({super.key, required this.api});
  final ApiClient api;

  @override
  State<ProjectWriter> createState() => _ProjectWriterState();
}

class _ProjectWriterState extends State<ProjectWriter> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController();
  final country = TextEditingController();
  final institution = TextEditingController(text:'National Open University of Nigeria');
  final programme = TextEditingController();
  final topic = TextEditingController();
  final words = TextEditingController();
  final requirements = TextEditingController();
  String region = 'nigeria', level = 'undergraduate';
  String? faculty, scope;
  DateTime? deadline;
  bool agreed = false;
  bool opening = false;
  late Future<Map<String, dynamic>> config = _load();

  Future<Map<String, dynamic>> _load() => widget.api.getJson('/project-writer').then(unpack);

  @override
  void dispose() {
    for (final field in [name,country,institution,programme,topic,words,requirements]) {
      field.dispose();
    }
    super.dispose();
  }

  String estimate(Map<String,dynamic> data) {
    final pricing = (data['pricing'] as Map? ?? const {})[level] as Map?;
    if (faculty == 'computing') return 'Custom quote';
    if (region == 'nigeria') return naira(((pricing?['local'] as int?) ?? 0)*100);
    final count = int.tryParse(words.text);
    if (count == null || count < 500) return 'Enter expected word count';
    final rate = (pricing?['rate'] as num?) ?? 0;
    final min = (pricing?['minimum'] as num?) ?? 0;
    final total = (count*rate).ceil();
    return '\$${total < min ? min : total} USD';
  }

  Future<void> _date() async {
    final now = DateUtils.dateOnly(DateTime.now());
    final selected = await showDatePicker(context:context,initialDate: deadline ?? now,
      firstDate:now,lastDate:DateTime(now.year+3));
    if (selected != null && mounted) setState(() => deadline = selected);
  }

  Future<void> send(Map<String,dynamic> data) async {
    if (opening || !form.currentState!.validate()) return;
    if (!agreed || deadline == null) {
      nuMessage(context,'Choose a delivery date and confirm the project brief.');
      return;
    }
    final phone = '${data['whatsapp']}';
    if (!RegExp(r'^[1-9][0-9]{9,14}$').hasMatch(phone)) {
      nuMessage(context,'The website contact details could not be verified.');
      return;
    }
    final selected = records(data['faculties']).firstWhere((item)=>item['id']==faculty);
    final delivery = MaterialLocalizations.of(context).formatMediumDate(deadline!);
    final message = [
      'Hello NOUN Update, I would like support with my final project.',
      'Name: ${name.text.trim()}',
      'Location: ${region == 'nigeria' ? 'Nigeria' : country.text.trim()}',
      'Study level: $level', 'Institution: ${institution.text.trim()}',
      "Faculty: ${selected['label']}", 'Programme: ${programme.text.trim()}',
      'Topic: ${topic.text.trim()}', 'Support required: $scope',
      if (words.text.trim().isNotEmpty) 'Expected word count: ${words.text.trim()}',
      'Required delivery date: $delivery', 'Displayed estimate: ${estimate(data)}',
      if (requirements.text.trim().isNotEmpty) 'Requirements: ${requirements.text.trim()}',
    ].join('\n');
    final proceed = await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Review your project brief'),
      content:SingleChildScrollView(child:SelectableText(message)),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Edit')),
        FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Open WhatsApp')),
      ],
    ));
    if (proceed != true || !mounted) return;
    setState(() => opening = true);
    try {
      final uri=Uri.https('wa.me','/$phone',{'text':message});
      if (!await launchUrl(uri,mode:LaunchMode.externalApplication) && mounted) {
        nuMessage(context,'WhatsApp could not open.');
      }
    } catch (_) {
      if(mounted)nuMessage(context,'WhatsApp could not open.');
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  Widget _field(String label, TextEditingController controller, int limit,
      {bool required = true, int lines = 1}) => Padding(
    padding:const EdgeInsets.only(bottom:10),
    child:TextFormField(controller:controller, maxLength:limit,maxLines:lines,
      decoration:InputDecoration(labelText:label, counterText:''),
      validator:required?(value)=>(value??'').trim().isEmpty?'Enter $label.':null:null),
  );

  @override
  Widget build(BuildContext context) => NuPage(
    title:'Hire a Writer',
    child:FutureBuilder<Map<String,dynamic>>(future:config,builder:(context,snapshot){
      final data = snapshot.data;
      return ListView(padding:const EdgeInsets.all(16),children:[
        const GlassHero(title:'Final project support',subtitle:'Prepare your topic, requirements and delivery date.',
          icon:Icons.border_color_outlined),
        const SizedBox(height:12),
        if (snapshot.hasError)
          StudyError(feature:'Project support',error:snapshot.error!,retry:()=>setState(()=>config=_load()))
        else if(data==null)
          const LinearProgressIndicator()
        else
          Form(key:form,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            _field('Full name',name,90),
            DropdownButtonFormField<String>(
              initialValue:region,decoration:const InputDecoration(labelText:'Student location'),
              items:const [DropdownMenuItem(value:'nigeria',child:Text('Nigeria')),
                DropdownMenuItem(value:'international',child:Text('Outside Nigeria'))],
              onChanged:(value)=>setState(()=>region=value??'nigeria'),
            ),
            const SizedBox(height:10),
            if(region=='international')_field('Country',country,70),
            DropdownButtonFormField<String>(
              initialValue:level,decoration:const InputDecoration(labelText:'Study level'),
              items:const [DropdownMenuItem(value:'undergraduate',child:Text('Undergraduate')),
                DropdownMenuItem(value:'postgraduate',child:Text('Postgraduate'))],
              onChanged:(value)=>setState(()=>level=value??'undergraduate'),
            ),
            const SizedBox(height:10),
            _field('Institution',institution,120),
            _choice('Faculty',records(data['faculties']),faculty,(value)=>setState(()=>faculty=value)),
            _field('Programme',programme,120),
            _field('Approved or proposed topic',topic,500,lines:3),
            _choice('Support required',records(data['scopes']),scope,(value)=>setState(()=>scope=value)),
            TextFormField(controller:words,keyboardType:TextInputType.number,
              decoration:const InputDecoration(labelText:'Expected word count'),
              onChanged:(_)=>setState((){}),
              validator:(value){
                if ((value??'').isEmpty && (region=='nigeria'||faculty=='computing')) return null;
                final count=int.tryParse(value??'');
                return count==null||count<500||count>100000?'Enter a word count between 500 and 100,000.':null;
              }),
            OutlinedButton.icon(onPressed:_date,icon:const Icon(Icons.calendar_today_outlined),
              label:Text(deadline==null?'Choose a delivery date':MaterialLocalizations.of(context).formatMediumDate(deadline!))),
            const SizedBox(height:8),
            _field('Supervisor requirements',requirements,1000,required:false,lines:3),
            NuPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              const Text('Website estimate'),
              Text(estimate(data),style:Theme.of(context).textTheme.titleLarge),
              const Text('NOUN Update confirms scope and the final price in WhatsApp.'),
            ])),
            CheckboxListTile(contentPadding:EdgeInsets.zero,value:agreed,
              onChanged:(value)=>setState(()=>agreed=value??false),
              title:const Text('I will review the work and follow my institution’s rules.')),
            GlassAction(label:'Review WhatsApp brief',icon:Icons.chat_bubble_outline,
              onPressed:opening?null:()=>send(data)),
          ])),
      ]);
    }),
  );

  Widget _choice(String label,List<Map<String,dynamic>> options,String? selected,ValueChanged<String?> onChanged) =>
    Padding(padding:const EdgeInsets.only(bottom:10),child:DropdownButtonFormField<String>(
      isExpanded:true,initialValue:selected,decoration:InputDecoration(labelText:label),
      items:[for(final item in options) DropdownMenuItem<String>(value:'${item['id']}',
        child:Text('${item['label']}',overflow:TextOverflow.ellipsis))],
      validator:(value)=>value==null?'Choose ${label.toLowerCase()}.':null,onChanged:onChanged));
}
