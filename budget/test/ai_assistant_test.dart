import 'dart:convert';

import 'package:budget/struct/aiAssistant/aiClient.dart';
import 'package:budget/struct/aiAssistant/aiTransactionParser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  DateTime today = DateTime(2026, 12, 2);

  group('reading the model\'s answer', () {
    test('a single expense', () {
      AiAssistantReply reply = parseAiReply(
        jsonEncode({
          "message": "Zomato, 300 under Food. Shall I add it?",
          "transactions": [
            {
              "amount": 300,
              "type": "expense",
              "title": "Zomato",
              "category": "Food",
              "subcategory": null,
              "account": null,
              "date": "2026-12-02",
              "note": ""
            }
          ]
        }),
        today: today,
      );
      expect(reply.message, contains("Zomato"));
      expect(reply.transactions.length, 1);
      AiDraftTransaction t = reply.transactions.single;
      expect(t.amount, 300);
      expect(t.isIncome, isFalse);
      expect(t.title, "Zomato");
      expect(t.category, "Food");
      expect(t.subcategory, isNull);
      expect(t.account, isNull);
      expect(t.date, DateTime(2026, 12, 2));
      expect(t.note, isNull);
    });

    test('several payments, income, and amounts written as text', () {
      AiAssistantReply reply = parseAiReply(
        jsonEncode({
          "message": "ok",
          "transactions": [
            {"amount": "₹150", "type": "expense", "title": "Uber"},
            {"amount": "1.5k", "type": "expense", "title": "Petrol"},
            {"amount": "2L", "type": "income", "title": "Bonus"},
            {"amount": -20, "type": "expense", "title": "Chai"},
            {"amount": 0, "type": "expense", "title": "Nothing"},
            {"type": "expense", "title": "No amount"},
          ]
        }),
        today: today,
      );
      expect(reply.transactions.map((t) => t.amount).toList(),
          [150, 1500, 200000, 20]);
      expect(reply.transactions[2].isIncome, isTrue);
      expect(reply.transactions[3].isIncome, isFalse);
    });

    test('JSON wrapped in a code fence or surrounded by text', () {
      String fenced = "Sure!\n```json\n" +
          jsonEncode({
            "message": "Added?",
            "transactions": [
              {"amount": 500, "type": "expense", "title": "Zomato"}
            ]
          }) +
          "\n```";
      expect(
          parseAiReply(fenced, today: today).transactions.single.amount, 500);

      String loose = 'Here you go: {"message":"hi","transactions":[]} thanks';
      AiAssistantReply reply = parseAiReply(loose, today: today);
      expect(reply.message, "hi");
      expect(reply.transactions, isEmpty);
    });

    test('a plain text answer adds nothing', () {
      AiAssistantReply reply =
          parseAiReply("How much did you spend?", today: today);
      expect(reply.message, "How much did you spend?");
      expect(reply.transactions, isEmpty);
    });

    test('a single transaction object instead of a list', () {
      AiAssistantReply reply = parseAiReply(
          '{"message":"ok","transaction":{"amount":99,"title":"Chai"}}',
          today: today);
      expect(reply.transactions.single.title, "Chai");
      expect(reply.transactions.single.isIncome, isFalse);
    });

    test('"null" strings and bad dates are ignored', () {
      AiAssistantReply reply = parseAiReply(
        jsonEncode({
          "transactions": [
            {
              "amount": 10,
              "title": "Tea",
              "category": "null",
              "account": "None",
              "date": "not a date"
            },
            {"amount": 10, "title": "Far", "date": "2099-01-01"},
            {"amount": 10, "title": "Yesterday", "date": "2026-12-01T10:00:00"},
          ]
        }),
        today: today,
      );
      expect(reply.transactions[0].category, isNull);
      expect(reply.transactions[0].account, isNull);
      expect(reply.transactions[0].date, isNull);
      expect(reply.transactions[1].date, isNull);
      expect(reply.transactions[2].date, DateTime(2026, 12, 1));
      // No message given but there are transactions: no filler text
      expect(reply.message, "");
    });
  });

  group('the prompt', () {
    test('lists categories, accounts, default account and today', () {
      String prompt = buildAiSystemPrompt(
        categories: [
          AiCategoryInfo("Food", isIncome: false),
          AiCategoryInfo("Swiggy", isIncome: false, parent: "Food"),
          AiCategoryInfo("Salary", isIncome: true),
        ],
        accounts: [
          AiAccountInfo("Bank", currency: "inr"),
          AiAccountInfo("HDFC Card", currency: "inr", isCreditCard: true),
        ],
        defaultAccount: "Bank",
        today: today,
      );
      expect(prompt, contains("- Food [expense]"));
      expect(prompt, contains("- Swiggy (inside Food) [expense]"));
      expect(prompt, contains("- Salary [income]"));
      expect(prompt, contains("- HDFC Card (INR, credit card)"));
      expect(prompt, contains("default when none is named: Bank"));
      expect(prompt, contains("Today is 2026-12-02 (Wednesday)"));
    });
  });

  group('spoken yes / no', () {
    test('English and Hinglish yes', () {
      for (String yes in [
        "yes",
        "Yes please",
        "yeah add it",
        "ok",
        "haan",
        "Haan ji",
        "theek hai",
        "haan kar do",
        "sure go ahead",
        "हाँ",
        "ठीक है",
      ]) {
        expect(understandYesNo(yes), isTrue, reason: yes);
      }
    });

    test('English and Hinglish no', () {
      for (String no in [
        "no",
        "No thanks",
        "cancel",
        "nahi",
        "nahin yaar",
        "mat karo",
        "galat hai",
        "नहीं",
      ]) {
        expect(understandYesNo(no), isFalse, reason: no);
      }
    });

    test('unclear answers are not guessed', () {
      for (String unclear in [
        "",
        "hmm",
        "what",
        "don't add it",
        "make it 400",
        "kya",
        "nothing",
      ]) {
        expect(understandYesNo(unclear), isNull, reason: unclear);
      }
    });
  });

  group('AI service client', () {
    test('lists chat models newest first and leaves out speech models',
        () async {
      late http.Request seen;
      MockClient mock = MockClient((request) async {
        seen = request;
        return http.Response(
            jsonEncode({
              "data": [
                {"id": "llama-3.1-8b-instant", "created": 100},
                {"id": "whisper-large-v3", "created": 300},
                {"id": "llama-3.3-70b-versatile", "created": 200},
                {"id": "meta-llama/llama-guard-4-12b", "created": 400},
                {"id": "openai/gpt-oss-20b", "created": 250, "active": false},
              ]
            }),
            200);
      });
      AiClient client = AiClient(
          baseUrl: "https://api.groq.com/openai/v1/",
          apiKey: " gsk_test ",
          httpClient: mock);
      List<AiModel> models = await client.listModels();
      expect(seen.url.toString(), "https://api.groq.com/openai/v1/models");
      expect(seen.headers["Authorization"], "Bearer gsk_test");
      expect(models.map((m) => m.id).toList(),
          ["llama-3.3-70b-versatile", "llama-3.1-8b-instant"]);
    });

    test('marks OpenRouter\'s free models and tidies Gemini names', () async {
      MockClient mock = MockClient((request) async => http.Response(
          jsonEncode({
            "data": [
              {
                "id": "meta-llama/llama-3.3-70b-instruct:free",
                "pricing": {"prompt": "0", "completion": "0"}
              },
              {
                "id": "openai/gpt-4o",
                "pricing": {"prompt": "0.0000025", "completion": "0.00001"}
              },
              {"id": "models/gemini-2.5-flash"},
              {"id": "models/text-embedding-004"},
            ]
          }),
          200));
      List<AiModel> models =
          await AiClient(baseUrl: "https://x", apiKey: "k", httpClient: mock)
              .listModels();
      Map<String, AiModel> byId = {for (AiModel m in models) m.id: m};
      expect(byId["meta-llama/llama-3.3-70b-instruct:free"]!.isFree, isTrue);
      expect(byId["openai/gpt-4o"]!.isFree, isFalse);
      expect(byId["models/gemini-2.5-flash"]!.displayName, "gemini-2.5-flash");
      expect(byId.containsKey("models/text-embedding-004"), isFalse);
    });

    test('sends the chat request and reads the answer', () async {
      late Map<String, dynamic> sent;
      MockClient mock = MockClient((request) async {
        expect(request.url.path, "/openai/v1/chat/completions");
        sent = jsonDecode(request.body);
        return http.Response(
            jsonEncode({
              "choices": [
                {
                  "message": {
                    "role": "assistant",
                    "content": '{"message":"hi"}'
                  }
                }
              ]
            }),
            200);
      });
      String answer = await AiClient(
              baseUrl: "https://api.groq.com/openai/v1",
              apiKey: "k",
              httpClient: mock)
          .chat(model: "llama-3.3-70b-versatile", messages: [
        AiChatMessage("system", "rules"),
        AiChatMessage("user", "Zomato 300"),
      ]);
      expect(answer, '{"message":"hi"}');
      expect(sent["model"], "llama-3.3-70b-versatile");
      expect(sent["response_format"], {"type": "json_object"});
      expect(sent["messages"][1], {"role": "user", "content": "Zomato 300"});
    });

    test('retries without JSON mode when the model does not support it',
        () async {
      int calls = 0;
      MockClient mock = MockClient((request) async {
        calls++;
        Map<String, dynamic> body = jsonDecode(request.body);
        if (body.containsKey("response_format")) {
          return http.Response(
              '{"error":{"message":"response_format is not supported"}}', 400);
        }
        return http.Response(
            jsonEncode({
              "choices": [
                {
                  "message": {"content": "plain"}
                }
              ]
            }),
            200);
      });
      String answer =
          await AiClient(baseUrl: "https://x", apiKey: "k", httpClient: mock)
              .chat(model: "m", messages: [AiChatMessage("user", "hi")]);
      expect(answer, "plain");
      expect(calls, 2);
    });

    test('explains common errors in plain words', () async {
      Future<String> errorFor(int status, String body) async {
        MockClient mock =
            MockClient((request) async => http.Response(body, status));
        try {
          await AiClient(baseUrl: "https://x", apiKey: "k", httpClient: mock)
              .chat(model: "m", messages: [AiChatMessage("user", "hi")]);
        } on AiException catch (e) {
          return e.message;
        }
        return "no error";
      }

      expect(await errorFor(401, "{}"), contains("API key"));
      expect(await errorFor(429, "{}"), contains("free limit"));
      expect(await errorFor(404, "{}"), contains("Model not found"));
      expect(await errorFor(503, "{}"), contains("problems"));
      expect(await errorFor(400, '{"error":{"message":"bad model name"}}'),
          "bad model name");
    });

    test('refuses to call without a key or address', () async {
      expect(() => AiClient(baseUrl: "https://x", apiKey: " ").listModels(),
          throwsA(isA<AiException>()));
      expect(() => AiClient(baseUrl: "", apiKey: "k").listModels(),
          throwsA(isA<AiException>()));
    });
  });
}
