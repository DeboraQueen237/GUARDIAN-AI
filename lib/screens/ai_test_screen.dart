// ─────────────────────────────────────────────────────────────
// Guardian AI — Page de test des modèles IA
// ─────────────────────────────────────────────────────────────
// Ajoute ce fichier dans lib/screens/ai_test_screen.dart
// C'est une page de debug pour tester les .tflite directement
// dans Flutter avant d'activer l'app en production.
//
// Pour y accéder : ajoute un bouton dans tes paramètres qui
// navigue vers AiTestScreen()
// ─────────────────────────────────────────────────────────────

import 'package:flutter/material.dart';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'dart:math';

class AiTestScreen extends StatefulWidget {
  const AiTestScreen({super.key});

  @override
  State<AiTestScreen> createState() => _AiTestScreenState();
}

class _AiTestScreenState extends State<AiTestScreen> {
  // ── Résultats des tests ────────────────────────────────────
  String _audioStatus    = "Non testé";
  String _movementStatus = "Non testé";
  List<Map<String, dynamic>> _audioResults    = [];
  List<Map<String, dynamic>> _movementResults = [];
  bool _isLoading = false;

  // ── Classes attendues ─────────────────────────────────────
  final List<String> _audioClasses    = ["normal", "scream", "keyword"];
  final List<String> _movementClasses = ["normal", "fall", "fight", "running"];

  // ─────────────────────────────────────────────────────────
  // TEST MODÈLE AUDIO
  // Input : [1, 32, 13] float32
  // Output : [1, 3] float32
  // ─────────────────────────────────────────────────────────
  Future<void> _testAudioModel() async {
    setState(() {
      _audioStatus = "Test en cours...";
      _audioResults = [];
    });

    try {
      // 1. Charger le modèle
      final interpreter = await Interpreter.fromAsset(
        'assets/ml/audio_model.tflite',
      );

      // 2. Vérifier les dimensions
      final inputShape  = interpreter.getInputTensor(0).shape;
      final outputShape = interpreter.getOutputTensor(0).shape;

      debugPrint("Audio - Input shape:  $inputShape");   // doit être [1, 32, 13]
      debugPrint("Audio - Output shape: $outputShape");  // doit être [1, 3]

      if (inputShape.toString() != "[1, 32, 13]") {
        setState(() {
          _audioStatus = "❌ ERREUR : Input shape incorrect\n"
              "Reçu: $inputShape\n"
              "Attendu: [1, 32, 13]";
        });
        interpreter.close();
        return;
      }

      // 3. Créer un input de test (données aléatoires)
      final random = Random();
      final input = List.generate(
        1, (_) => List.generate(
          32, (_) => List.generate(
            13, (_) => (random.nextDouble() * 2 - 1),  // valeurs entre -1 et 1
          ),
        ),
      );

      // 4. Préparer l'output
      final output = List.generate(1, (_) => List.filled(3, 0.0));

      // 5. Inférence
      interpreter.run(input, output);
      interpreter.close();

      // 6. Softmax pour avoir des probabilités
      final probs = _softmax(List<double>.from(output[0]));

      // 7. Afficher les résultats
      setState(() {
        _audioStatus = "✅ Modèle fonctionnel\n"
            "Shape entrée : $inputShape\n"
            "Shape sortie : $outputShape";
        _audioResults = List.generate(
          _audioClasses.length,
          (i) => {
            "class": _audioClasses[i],
            "prob":  probs[i],
          },
        );
      });
    } catch (e) {
      setState(() {
        _audioStatus = "❌ Erreur : $e";
      });
    }
  }

  // ─────────────────────────────────────────────────────────
  // TEST MODÈLE MOUVEMENT
  // Input : [1, 50, 6] float32
  // Output : [1, 4] float32
  // ─────────────────────────────────────────────────────────
  Future<void> _testMovementModel() async {
    setState(() {
      _movementStatus = "Test en cours...";
      _movementResults = [];
    });

    try {
      final interpreter = await Interpreter.fromAsset(
        'assets/ml/movement_model.tflite',
      );

      final inputShape  = interpreter.getInputTensor(0).shape;
      final outputShape = interpreter.getOutputTensor(0).shape;

      debugPrint("Movement - Input shape:  $inputShape");   // doit être [1, 50, 6]
      debugPrint("Movement - Output shape: $outputShape");  // doit être [1, 4]

      if (inputShape.toString() != "[1, 50, 6]") {
        setState(() {
          _movementStatus = "❌ ERREUR : Input shape incorrect\n"
              "Reçu: $inputShape\n"
              "Attendu: [1, 50, 6]";
        });
        interpreter.close();
        return;
      }

      // Input de test : simule accéléromètre + gyroscope
      final random = Random();
      final input = List.generate(
        1, (_) => List.generate(
          50, (_) => List.generate(
            6, (_) => (random.nextDouble() * 4 - 2),  // valeurs entre -2 et 2 (unités g)
          ),
        ),
      );

      final output = List.generate(1, (_) => List.filled(4, 0.0));
      interpreter.run(input, output);
      interpreter.close();

      final probs = _softmax(List<double>.from(output[0]));

      setState(() {
        _movementStatus = "✅ Modèle fonctionnel\n"
            "Shape entrée : $inputShape\n"
            "Shape sortie : $outputShape";
        _movementResults = List.generate(
          _movementClasses.length,
          (i) => {
            "class": _movementClasses[i],
            "prob":  probs[i],
          },
        );
      });
    } catch (e) {
      setState(() {
        _movementStatus = "❌ Erreur : $e";
      });
    }
  }

  // ── Test des deux en même temps ────────────────────────────
  Future<void> _testAll() async {
    setState(() => _isLoading = true);
    await _testAudioModel();
    await _testMovementModel();
    setState(() => _isLoading = false);
  }

  // ── Softmax ────────────────────────────────────────────────
  List<double> _softmax(List<double> logits) {
    final maxVal = logits.reduce(max);
    final exps   = logits.map((x) => exp(x - maxVal)).toList();
    final sum    = exps.reduce((a, b) => a + b);
    return exps.map((e) => e / sum).toList();
  }

  // ─────────────────────────────────────────────────────────
  // UI
  // ─────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Test Modèles IA"),
        backgroundColor: Colors.deepPurple,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Bouton test tout ───────────────────────────
            ElevatedButton.icon(
              onPressed: _isLoading ? null : _testAll,
              icon: _isLoading
                  ? const SizedBox(
                      width: 20, height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.play_arrow),
              label: Text(_isLoading ? "Test en cours..." : "Tester les deux modèles"),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.deepPurple,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.all(16),
              ),
            ),

            const SizedBox(height: 24),

            // ── Résultat Audio ─────────────────────────────
            _buildModelCard(
              title: "🎤 Modèle Audio",
              subtitle: "Détection cris & mots-clés",
              status: _audioStatus,
              results: _audioResults,
              onTest: _testAudioModel,
              color: Colors.blue,
            ),

            const SizedBox(height: 16),

            // ── Résultat Mouvement ─────────────────────────
            _buildModelCard(
              title: "📱 Modèle Mouvement",
              subtitle: "Détection chutes & bagarres",
              status: _movementStatus,
              results: _movementResults,
              onTest: _testMovementModel,
              color: Colors.orange,
            ),

            const SizedBox(height: 24),

            // ── Explication ────────────────────────────────
            Card(
              color: Colors.grey[100],
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Text(
                      "Comment interpréter les résultats ?",
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    SizedBox(height: 8),
                    Text(
                      "• Les probabilités doivent sommer à ~1.0\n"
                      "• Sur des données aléatoires, chaque classe\n"
                      "  devrait avoir ~33% (audio) ou ~25% (mouvement)\n"
                      "• Si une classe dépasse 90% sur données aléatoires\n"
                      "  → le modèle est biaisé, ré-entraîne-le\n"
                      "• ❌ sur le shape = le .tflite est incompatible",
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModelCard({
    required String title,
    required String subtitle,
    required String status,
    required List<Map<String, dynamic>> results,
    required VoidCallback onTest,
    required Color color,
  }) {
    final bool hasError = status.contains("❌");
    final bool isOk     = status.contains("✅");

    return Card(
      elevation: 3,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // En-tête
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: TextStyle(
                    fontSize: 16, fontWeight: FontWeight.bold, color: color,
                  )),
                  Text(subtitle, style: TextStyle(
                    fontSize: 12, color: Colors.grey[600],
                  )),
                ]),
                TextButton(onPressed: onTest, child: const Text("Tester")),
              ],
            ),
            const Divider(),

            // Statut
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: hasError
                    ? Colors.red[50]
                    : isOk
                        ? Colors.green[50]
                        : Colors.grey[100],
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                status,
                style: TextStyle(
                  fontSize: 12,
                  color: hasError
                      ? Colors.red[800]
                      : isOk
                          ? Colors.green[800]
                          : Colors.grey[700],
                  fontFamily: 'monospace',
                ),
              ),
            ),

            // Barres de probabilité
            if (results.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text(
                "Probabilités (input aléatoire) :",
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 8),
              ...results.map((r) {
                final prob  = (r["prob"] as double);
                final label = r["class"] as String;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(children: [
                    SizedBox(
                      width: 70,
                      child: Text(label, style: const TextStyle(fontSize: 12)),
                    ),
                    Expanded(
                      child: LinearProgressIndicator(
                        value: prob,
                        backgroundColor: Colors.grey[200],
                        valueColor: AlwaysStoppedAnimation<Color>(color),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      "${(prob * 100).toStringAsFixed(1)}%",
                      style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                    ),
                  ]),
                );
              }),
            ],
          ],
        ),
      ),
    );
  }
}
