import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'face_recognition_service.dart';
import 'dart:io';

class KnownPeoplePage extends StatefulWidget {
  final FaceRecognitionService service;

  const KnownPeoplePage({
    super.key,
    required this.service,
  });

  @override
  State<KnownPeoplePage> createState() =>
      _KnownPeoplePageState();
}

class _KnownPeoplePageState extends State<KnownPeoplePage> {
  final ImagePicker _picker = ImagePicker();

  final TextEditingController _nameController =
  TextEditingController();

  final List<String> _imagePaths = [];

  bool _consentGranted = false;
  bool _loading = false;

Future<void> _captureFace() async {
if (_loading ||
!_consentGranted ||
_imagePaths.length >= 3) {
return;
}

setState(() => _loading = true);

try {
final image = await _picker.pickImage(
source: ImageSource.camera,
imageQuality: 90,
maxWidth: 1600,
);

if (image == null) return;

if (!mounted) {
await File(image.path).delete();
return;
}

setState(() {
_imagePaths.add(image.path);
});
} catch (e) {
if (!mounted) return;

ScaffoldMessenger.of(context).showSnackBar(
const SnackBar(
content: Text('تعذر التقاط الصورة'),
),
);
} finally {
if (mounted) {
setState(() => _loading = false);
}
}
}
  Future<void> _registerPerson() async {
    if (_loading) return;

    final name = _nameController.text.trim();

    if (name.isEmpty ||
        !_consentGranted ||
        _imagePaths.length != 3) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'أدخل الاسم وأكد الموافقة والتقط 3 صور',
          ),
        ),
      );
      return;
    }

    setState(() => _loading = true);

    try {
      final success = await widget.service.registerPerson(
        name: name,
        imagePaths: List<String>.from(_imagePaths),
        consentGranted: _consentGranted,
      );

      if (!mounted) return;

      if (success) {
        await _clearCapturedImages();

        if (!mounted) return;

        _nameController.clear();

        setState(() {
          _consentGranted = false;
        });
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            success
                ? 'تم تسجيل الشخص بنجاح'
                : 'تعذر تسجيل الشخص، تأكد من وضوح الوجه',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('حدث خطأ أثناء تسجيل الشخص'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }
  Future<void> _clearCapturedImages() async {
    final paths = List<String>.from(_imagePaths);

    _imagePaths.clear();

    for (final path in paths) {
      try {
        final file = File(path);

        if (await file.exists()) {
          await file.delete();
        }
      } catch (e) {
        debugPrint('Temporary image deletion error: $e');
      }
    }
  }
  Future<void> _cancelRegistration() async {
    if (_loading) return;

    setState(() => _loading = true);

    try {
      await _clearCapturedImages();

      if (!mounted) return;

      _nameController.clear();

      setState(() {
        _consentGranted = false;
      });
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }
  Future<void> _deletePerson(KnownPerson person) async {
    if (_loading) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف شخص'),
        content: Text(
          'هل تريد حذف ${person.name} وبصمات وجهه؟',
        ),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted || _loading) return;

    setState(() => _loading = true);

    try {
      final success = await widget.service.deletePerson(
        person.id,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            success
                ? 'تم حذف الشخص وبصماته'
                : 'الشخص غير موجود',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تعذر حذف الشخص'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }
@override
void dispose() {
_clearCapturedImages();
_nameController.dispose();
super.dispose();
}

@override
Widget build(BuildContext context) {
final people = widget.service.knownPeople;

return PopScope(
canPop: !_loading,
child: Scaffold(
appBar: AppBar(
title: const Text('الأشخاص المعروفون'),
),
body: ListView(
padding: const EdgeInsets.all(16),
children: [
const Text(
'إضافة شخص جديد',
style: TextStyle(
fontSize: 22,
fontWeight: FontWeight.bold,
),
),

const SizedBox(height: 16),

TextField(
controller: _nameController,
enabled: !_loading,
decoration: const InputDecoration(
labelText: 'اسم الشخص',
prefixIcon: Icon(Icons.person),
border: OutlineInputBorder(),
),
),

const SizedBox(height: 12),

CheckboxListTile(
title: const Text(
'الشخص موافق على تسجيل بصمة وجهه',
),
value: _consentGranted,
onChanged: _loading || _imagePaths.isNotEmpty
? null
: (value) {
setState(() {
_consentGranted = value ?? false;
});
},
),

const SizedBox(height: 12),

Text(
'الصور الملتقطة: ${_imagePaths.length} / 3',
style: const TextStyle(fontSize: 16),
),

const SizedBox(height: 8),

LinearProgressIndicator(
value: _imagePaths.length / 3,
),

const SizedBox(height: 16),

OutlinedButton.icon(
onPressed: _loading ||
!_consentGranted ||
_imagePaths.length >= 3
? null
: _captureFace,
icon: const Icon(Icons.camera_alt),
label: const Text('التقاط صورة للوجه'),
),

const SizedBox(height: 8),

ElevatedButton.icon(
onPressed: _loading ||
!_consentGranted ||
_imagePaths.length != 3
? null
: _registerPerson,
icon: const Icon(Icons.person_add),
label: const Text('تسجيل الشخص'),
),

TextButton(
onPressed:
_loading ? null : _cancelRegistration,
child: const Text('إلغاء التسجيل'),
),

if (_loading)
const Center(
child: CircularProgressIndicator(),
),

const SizedBox(height: 24),

const Divider(),

Text(
'الأشخاص المسجلون (${people.length})',
style: const TextStyle(
fontSize: 20,
fontWeight: FontWeight.bold,
),
),

const SizedBox(height: 12),

if (people.isEmpty)
const Center(
child: Text('لا يوجد أشخاص مسجلون'),
),

...people.map(
(person) => Card(
child: ListTile(
leading: const CircleAvatar(
child: Icon(Icons.person),
),
title: Text(person.name),
subtitle: Text(
'عدد البصمات: ${person.embeddings.length}',
),
trailing: IconButton(
tooltip: 'حذف ${person.name}',
icon: const Icon(
Icons.delete_outline,
color: Colors.red,
),
onPressed: _loading
? null
: () => _deletePerson(person),
),
),
),
),
],
),
),
);
}
}