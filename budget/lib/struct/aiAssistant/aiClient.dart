import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

// Talks to any AI provider with an OpenAI-compatible API (Groq, Gemini,
// OpenRouter, ...). Plain Dart so it can be tested with a fake http.Client.

class AiProvider {
  const AiProvider({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.keyUrl,
    required this.description,
    this.defaultModel,
  });

  final String id;
  final String name;

  /// Base of the OpenAI-compatible API, without a trailing slash
  final String baseUrl;

  /// Where to get an API key
  final String keyUrl;
  final String description;
  final String? defaultModel;

  bool get isCustom => id == "custom";
}

const List<AiProvider> aiProviders = [
  AiProvider(
    id: "groq",
    name: "Groq",
    baseUrl: "https://api.groq.com/openai/v1",
    keyUrl: "https://console.groq.com/keys",
    description: "Free API key, very fast",
    defaultModel: "llama-3.3-70b-versatile",
  ),
  AiProvider(
    id: "gemini",
    name: "Google Gemini",
    baseUrl: "https://generativelanguage.googleapis.com/v1beta/openai",
    keyUrl: "https://aistudio.google.com/apikey",
    description: "Free tier with a Google account",
  ),
  AiProvider(
    id: "openrouter",
    name: "OpenRouter",
    baseUrl: "https://openrouter.ai/api/v1",
    keyUrl: "https://openrouter.ai/keys",
    description: "Many models, some free",
  ),
  AiProvider(
    id: "custom",
    name: "Other (OpenAI-compatible)",
    baseUrl: "",
    keyUrl: "",
    description: "Any service with an OpenAI-compatible API",
  ),
];

AiProvider aiProviderById(String? id) {
  for (AiProvider provider in aiProviders) {
    if (provider.id == id) return provider;
  }
  return aiProviders.first;
}

class AiModel {
  const AiModel({required this.id, this.isFree = false, this.created});
  final String id;
  final bool isFree;
  final int? created;

  /// Gemini lists its models as "models/gemini-..."
  String get displayName =>
      id.startsWith("models/") ? id.substring("models/".length) : id;
}

class AiException implements Exception {
  AiException(this.message);
  final String message;
  @override
  String toString() => message;
}

class AiChatMessage {
  const AiChatMessage(this.role, this.content);
  final String role; // system, user or assistant
  final String content;
  Map<String, dynamic> toJson() => {"role": role, "content": content};
}

// Words in model ids that mark models which can't chat (speech, images,
// embeddings, moderation, ...)
const List<String> _nonChatModelMarkers = [
  "whisper",
  "tts",
  "embed",
  "guard",
  "moderation",
  "imagen",
  "image",
  "veo",
  "audio",
  "speech",
  "transcribe",
  "orpheus",
  "playai",
  "aqa",
  "live",
  "vision-preview",
  "dall-e",
  "rerank",
];

bool looksLikeChatModel(String id) {
  String lower = id.toLowerCase();
  for (String marker in _nonChatModelMarkers) {
    if (lower.contains(marker)) return false;
  }
  return true;
}

class AiClient {
  AiClient({
    required String baseUrl,
    required this.apiKey,
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 45),
  })  : baseUrl = baseUrl.trim().replaceAll(RegExp(r"/+$"), ""),
        httpClient = httpClient ?? http.Client();

  final String baseUrl;
  final String apiKey;
  final http.Client httpClient;
  final Duration timeout;

  Map<String, String> get _headers => {
        "Authorization": "Bearer " + apiKey.trim(),
        "Content-Type": "application/json",
        // OpenRouter uses these to show where requests come from
        "HTTP-Referer": "https://github.com/jameskokoska/Cashew",
        "X-Title": "Kharcha",
      };

  void _checkReady() {
    if (baseUrl == "" || !baseUrl.startsWith("http"))
      throw AiException("Enter the API address of your AI service");
    if (apiKey.trim() == "") throw AiException("Enter your API key");
  }

  AiException _errorFor(http.Response response) {
    String detail = "";
    try {
      dynamic body = jsonDecode(response.body);
      dynamic error = body is Map ? body["error"] : null;
      if (error is Map && error["message"] != null) {
        detail = error["message"].toString();
      } else if (error is String) {
        detail = error;
      } else if (body is List &&
          body.isNotEmpty &&
          body.first is Map &&
          body.first["error"] is Map) {
        detail = body.first["error"]["message"].toString();
      }
    } catch (_) {}
    switch (response.statusCode) {
      case 400:
        return AiException(
            detail == "" ? "The AI service rejected the request" : detail);
      case 401:
      case 403:
        return AiException(
            "The API key was not accepted. Check it in AI settings.");
      case 404:
        return AiException(
            "Model not found. Choose another model in AI settings.");
      case 429:
        return AiException(
            "Too many requests for your free limit. Wait a minute and try again, or pick another model.");
    }
    if (response.statusCode >= 500)
      return AiException(
          "The AI service is having problems right now. Try again shortly.");
    return AiException(detail == ""
        ? "The AI service answered with error " + response.statusCode.toString()
        : detail);
  }

  Future<List<AiModel>> listModels() async {
    _checkReady();
    http.Response response;
    try {
      response = await httpClient
          .get(Uri.parse(baseUrl + "/models"), headers: _headers)
          .timeout(timeout);
    } on TimeoutException {
      throw AiException("The AI service took too long to answer");
    } catch (e) {
      throw AiException(
          "Could not reach the AI service. Check your internet connection.");
    }
    if (response.statusCode != 200) throw _errorFor(response);

    dynamic body;
    try {
      body = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (e) {
      throw AiException(
          "The AI service sent a model list that could not be read");
    }
    List<dynamic> data = body is Map && body["data"] is List
        ? body["data"]
        : body is Map && body["models"] is List
            ? body["models"]
            : [];

    List<AiModel> models = [];
    for (dynamic entry in data) {
      if (entry is! Map) continue;
      String id = (entry["id"] ?? entry["name"] ?? "").toString();
      if (id == "" || !looksLikeChatModel(id)) continue;
      if (entry["active"] == false) continue;

      bool isFree = id.endsWith(":free");
      dynamic pricing = entry["pricing"];
      if (pricing is Map) {
        double? prompt = double.tryParse((pricing["prompt"] ?? "").toString());
        double? completion =
            double.tryParse((pricing["completion"] ?? "").toString());
        if (prompt == 0 && completion == 0) isFree = true;
      }
      dynamic created = entry["created"];
      models.add(AiModel(
        id: id,
        isFree: isFree,
        created: created is num ? created.toInt() : null,
      ));
    }
    // Newest first when the service says when models were added
    models.sort((a, b) {
      if (a.created != null && b.created != null && a.created != b.created)
        return b.created!.compareTo(a.created!);
      return a.displayName.compareTo(b.displayName);
    });
    return models;
  }

  Future<String> chat({
    required String model,
    required List<AiChatMessage> messages,
    bool jsonMode = true,
  }) async {
    _checkReady();
    if (model.trim() == "") throw AiException("Choose a model in AI settings");
    Map<String, dynamic> request = {
      "model": model,
      "messages": [for (AiChatMessage message in messages) message.toJson()],
      "temperature": 0.1,
      if (jsonMode) "response_format": {"type": "json_object"},
    };

    http.Response response;
    try {
      response = await httpClient
          .post(Uri.parse(baseUrl + "/chat/completions"),
              headers: _headers, body: jsonEncode(request))
          .timeout(timeout);
    } on TimeoutException {
      throw AiException("The AI service took too long to answer");
    } catch (e) {
      throw AiException(
          "Could not reach the AI service. Check your internet connection.");
    }

    // Some models don't support JSON mode: ask again without it
    if (jsonMode &&
        response.statusCode == 400 &&
        response.body.toLowerCase().contains("response_format")) {
      return chat(model: model, messages: messages, jsonMode: false);
    }
    if (response.statusCode != 200) throw _errorFor(response);

    try {
      dynamic body = jsonDecode(utf8.decode(response.bodyBytes));
      dynamic content = body["choices"][0]["message"]["content"];
      if (content is String) return content;
      if (content is List) {
        return content
            .map((part) => part is Map ? (part["text"] ?? "") : part)
            .join("");
      }
    } catch (_) {}
    throw AiException("The AI service sent an answer that could not be read");
  }
}
