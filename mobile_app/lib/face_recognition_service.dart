import 'package:tflite_flutter/tflite_flutter.dart';
import 'dart:io';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;
import 'dart:math' as math;
import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class KnownPerson {
  final String id;
  final String name;
  final List<List<double>> embeddings;

  KnownPerson({
    required this.id,
    required this.name,
    required this.embeddings,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'embeddings': embeddings,
    };
  }

  factory KnownPerson.fromJson(Map<String, dynamic> json) {
    return KnownPerson(
      id: json['id'] as String,
      name: json['name'] as String,
      embeddings: (json['embeddings'] as List)
          .map(
            (e) => (e as List)
            .map((v) => (v as num).toDouble())
            .toList(),
      )
          .toList(),
    );
  }
}
class FaceRecognitionService {
  Interpreter? _interpreter;
  final FaceDetector _faceDetector = FaceDetector(
    options: FaceDetectorOptions(
      performanceMode: FaceDetectorMode.accurate,
      enableLandmarks: true,
      enableContours: false,
      enableClassification: false,
      minFaceSize: 0.15,
    ),
  );

  final FlutterSecureStorage _secureStorage =
  const FlutterSecureStorage();

  static const String _storageKey = 'basira_known_people';

  final List<KnownPerson> _knownPeople = [];

  Future<void> initialize() async {
    _interpreter = await Interpreter.fromAsset(
      'assets/models/mobilefacenet.tflite',
    );

    print('FACE MODEL INPUT: ${_interpreter!.getInputTensor(0).shape}');
    print('FACE MODEL OUTPUT: ${_interpreter!.getOutputTensor(0).shape}');
    print('FACE INPUT TYPE: ${_interpreter!.getInputTensor(0).type}');
    print('FACE OUTPUT TYPE: ${_interpreter!.getOutputTensor(0).type}');

    await loadKnownPeople();

    print('KNOWN PEOPLE LOADED: ${_knownPeople.length}');
  }
  Future<List<Face>> detectFaces(String imagePath) async {
    final inputImage = InputImage.fromFilePath(imagePath);

    final faces = await _faceDetector.processImage(
      inputImage,
    );

    return faces;
  }
  img.Image? cropFace(img.Image image, Face face) {
    final rect = face.boundingBox;

    final left = rect.left.floor().clamp(0, image.width);
    final top = rect.top.floor().clamp(0, image.height);
    final right = rect.right.ceil().clamp(0, image.width);
    final bottom = rect.bottom.ceil().clamp(0, image.height);

    final width = right - left;
    final height = bottom - top;

    if (width <= 0 || height <= 0) return null;

    final croppedFace = img.copyCrop(
      image,
      x: left,
      y: top,
      width: width,
      height: height,
    );

    return img.copyResize(
      croppedFace,
      width: 112,
      height: 112,
      interpolation: img.Interpolation.linear,
    );
  }
  Future<img.Image?> loadFaceImage(String imagePath) async {
    final bytes = await File(imagePath).readAsBytes();

    final decodedImage = img.decodeImage(bytes);

    if (decodedImage == null) return null;

    return img.bakeOrientation(decodedImage);
  }
  List<List<List<List<double>>>> prepareModelInput(
      img.Image faceImage,
      ) {
    return [
      List.generate(
        112,
            (y) => List.generate(
          112,
              (x) {
            final pixel = faceImage.getPixel(x, y);

            return [
              (pixel.r.toDouble() - 127.5) / 128.0,
              (pixel.g.toDouble() - 127.5) / 128.0,
              (pixel.b.toDouble() - 127.5) / 128.0,
            ];
          },
        ),
      ),
    ];
  }
  List<double> generateEmbedding(img.Image faceImage) {
    final interpreter = _interpreter;

    if (interpreter == null) {
      throw StateError('Face model is not initialized');
    }

    final input = prepareModelInput(faceImage);

    final output = [
      List<double>.filled(192, 0.0),
    ];

    interpreter.run(input, output);

    return output.first;
  }
  double calculateSimilarity(
      List<double> first,
      List<double> second,
      ) {
    if (first.length != 192 || second.length != 192) {
      throw ArgumentError('Invalid embedding size');
    }

    double dotProduct = 0;
    double normFirst = 0;
    double normSecond = 0;

    for (int i = 0; i < first.length; i++) {
      dotProduct += first[i] * second[i];
      normFirst += first[i] * first[i];
      normSecond += second[i] * second[i];
    }

    if (normFirst == 0 || normSecond == 0) {
      return 0.0;
    }

    return dotProduct /
        (math.sqrt(normFirst) * math.sqrt(normSecond));
  }
  Future<List<double>?> extractFaceEmbedding(
      String imagePath,
      ) async {
    final image = await loadFaceImage(imagePath);

    if (image == null) return null;

    final tempDirectory =
    await Directory.systemTemp.createTemp('basira_face_');

    try {
      final correctedFile = File(
        '${tempDirectory.path}/corrected.jpg',
      );

      await correctedFile.writeAsBytes(
        img.encodeJpg(image, quality: 100),
      );

      final faces = await detectFaces(correctedFile.path);

      if (faces.length != 1) return null;

      final croppedFace = cropFace(image, faces.first);

      if (croppedFace == null) return null;

      return generateEmbedding(croppedFace);
    } finally {
      await tempDirectory.delete(recursive: true);
    }
  }
  Future<void> saveKnownPeople() async {
    final data = _knownPeople
        .map((person) => person.toJson())
        .toList();

    await _secureStorage.write(
      key: _storageKey,
      value: jsonEncode(data),
    );
  }

  Future<void> loadKnownPeople() async {
    final storedData = await _secureStorage.read(
      key: _storageKey,
    );

    if (storedData == null) {
      _knownPeople.clear();
      return;
    }

    final decoded = jsonDecode(storedData) as List;

    final people = decoded
        .map(
          (item) => KnownPerson.fromJson(
        Map<String, dynamic>.from(item as Map),
      ),
    )
        .toList();

    _knownPeople
      ..clear()
      ..addAll(people);
  }
  Future<bool> registerPerson({
    required String name,
    required List<String> imagePaths,
    required bool consentGranted,
  }) async {
    final cleanName = name.trim();

    if (!consentGranted ||
        cleanName.isEmpty ||
        imagePaths.length < 3) {
      return false;
    }

    final embeddings = <List<double>>[];

    for (final path in imagePaths) {
      final embedding = await extractFaceEmbedding(path);

      if (embedding != null &&
          embedding.length == 192 &&
          embedding.every((value) => value.isFinite)) {
        embeddings.add(embedding);
      }
    }

    if (embeddings.length < 3) return false;

    final person = KnownPerson(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: cleanName,
      embeddings: embeddings,
    );

    _knownPeople.add(person);

    try {
      await saveKnownPeople();
      return true;
    } catch (e) {
      _knownPeople.remove(person);
      rethrow;
    }
  }
  List<KnownPerson> get knownPeople =>
      List.unmodifiable(_knownPeople);

  Future<bool> deletePerson(String id) async {
    final index = _knownPeople.indexWhere(
          (person) => person.id == id,
    );

    if (index == -1) return false;

    final person = _knownPeople.removeAt(index);

    try {
      await saveKnownPeople();
      return true;
    } catch (e) {
      _knownPeople.insert(index, person);
      rethrow;
    }
  }
  KnownPerson? recognizePerson(List<double> embedding) {
    if (embedding.length != 192 ||
        embedding.any((value) => !value.isFinite)) {
      return null;
    }

    KnownPerson? bestPerson;

    double bestScore = -1.0;
    double secondBestScore = -1.0;

    const double threshold = 0.80;
    const double minimumMargin = 0.10;

    for (final person in _knownPeople) {
      double personScore = -1.0;

      for (final savedEmbedding in person.embeddings) {
        final score = calculateSimilarity(
          embedding,
          savedEmbedding,
        );

        if (score > personScore) {
          personScore = score;
        }
      }

      if (personScore > bestScore) {
        secondBestScore = bestScore;
        bestScore = personScore;
        bestPerson = person;
      } else if (personScore > secondBestScore) {
        secondBestScore = personScore;
      }
    }

    if (bestScore < threshold ||
        bestScore - secondBestScore < minimumMargin) {
      return null;
    }

    return bestPerson;
  }
  Future<List<String?>> recognizeFacesInImage(
      String imagePath,
      ) async {
    final image = await loadFaceImage(imagePath);

    if (image == null) {
      throw StateError('Unable to decode image');
    }

    final tempDirectory =
    await Directory.systemTemp.createTemp('basira_recognition_');

    try {
      final correctedFile = File(
        '${tempDirectory.path}/corrected.jpg',
      );

      await correctedFile.writeAsBytes(
        img.encodeJpg(image, quality: 100),
      );

      final faces = await detectFaces(correctedFile.path);

      final results = <String?>[];

      for (final face in faces) {
        final croppedFace = cropFace(image, face);

        if (croppedFace == null) {
          results.add(null);
          continue;
        }

        final embedding = generateEmbedding(croppedFace);

        final person = recognizePerson(embedding);

        results.add(person?.name);
      }

      return results;
    } finally {
      await tempDirectory.delete(recursive: true);
    }
  }
  Future<void> dispose() async {
    _interpreter?.close();
    _interpreter = null;

    await _faceDetector.close();
  }
}