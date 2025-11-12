import Foundation
import UIKit

struct OpenAIAdviceResponse: Codable {
    let utterance: String
}

struct OpenAICheckResponse: Codable {
    let status: String  // "ok" or "not_yet"
    let message: String?
}

class OpenAIService: ObservableObject {
    @Published var currentModel: String = "gpt-4o"

    private let apiKey: String
    private let endpoint = "https://api.openai.com/v1/chat/completions"

    private let systemPromptPhotographer = """
You are a photography coach. Give ONE short advice to the PHOTOGRAPHER.
"""

    private let systemPromptSubject = """
You are a photography coach. Give ONE short advice to the SUBJECT.
"""

    private let userPromptPhotographer = """
Analyze this photo. Give advice to the photographer about how to improve the shot.
"""

    private let userPromptSubject = """
Analyze this photo. If a person is visible, give advice to them about pose or expression. If the subject is animal/object/landscape, give advice to the photographer about how to interact with or direct the subject.
"""

    private var requestCount = 0
    private var adviceHistory: [String] = []
    private let maxHistoryCount = 5
    private var lastAdvice: String?
    private var shouldCheckPreviousAdvice = false

    init(apiKey: String) {
        self.apiKey = apiKey
    }

    func toggleModel() {
        currentModel = (currentModel == "gpt-4o") ? "gpt-4o-mini" : "gpt-4o"
        print("Switched to model: \(currentModel)")
    }

    func getAdvice(for image: UIImage, isCheckRequest: Bool = false, consecutiveNotOkCount: Int = 0) async throws -> (advice: String, nextAdvice: String?, isCheckMode: Bool, forceOk: Bool) {
        requestCount += 1

        // Check request: verify previous advice and potentially return next advice
        if isCheckRequest && lastAdvice != nil {
            print("Request #\(requestCount): Checking if previous advice was followed (consecutiveNotOk: \(consecutiveNotOkCount))")

            // Force OK after 2 consecutive not-ok results
            if consecutiveNotOkCount >= 2 {
                print("Forcing OK after 2 consecutive not-ok results")

                // Get next advice
                let isSubjectAdvice = (requestCount % 4 == 0 || requestCount % 4 == 3)
                var systemPrompt = isSubjectAdvice ? systemPromptSubject : systemPromptPhotographer
                var userPrompt = isSubjectAdvice ? userPromptSubject : userPromptPhotographer

                if !adviceHistory.isEmpty {
                    let historyText = adviceHistory.joined(separator: "\", \"")
                    let historyNote = "\n\nPrevious advice given (do NOT repeat these): \"\(historyText)\""
                    userPrompt += historyNote
                }

                let nextAdvice = try await requestAdvice(image: image, systemPrompt: systemPrompt, userPrompt: userPrompt)
                adviceHistory.append(nextAdvice)
                if adviceHistory.count > maxHistoryCount {
                    adviceHistory.removeFirst()
                }
                lastAdvice = nextAdvice

                return (advice: "OK: Good progress", nextAdvice: nextAdvice, isCheckMode: true, forceOk: true)
            }

            let (checkStatus, checkMessage) = try await checkPreviousAdvice(image: image, previousAdvice: lastAdvice!)

            if checkStatus == "ok" {
                // Get next advice
                let isSubjectAdvice = (requestCount % 4 == 0 || requestCount % 4 == 3)
                var systemPrompt = isSubjectAdvice ? systemPromptSubject : systemPromptPhotographer
                var userPrompt = isSubjectAdvice ? userPromptSubject : userPromptPhotographer

                if !adviceHistory.isEmpty {
                    let historyText = adviceHistory.joined(separator: "\", \"")
                    let historyNote = "\n\nPrevious advice given (do NOT repeat these): \"\(historyText)\""
                    userPrompt += historyNote
                }

                let nextAdvice = try await requestAdvice(image: image, systemPrompt: systemPrompt, userPrompt: userPrompt)
                adviceHistory.append(nextAdvice)
                if adviceHistory.count > maxHistoryCount {
                    adviceHistory.removeFirst()
                }
                lastAdvice = nextAdvice

                return (advice: "OK: \(checkMessage)", nextAdvice: nextAdvice, isCheckMode: true, forceOk: false)
            } else {
                // Not OK, repeat advice with "Not enough" prefix
                return (advice: "Not enough. \(lastAdvice!)", nextAdvice: nil, isCheckMode: true, forceOk: false)
            }
        }

        // Normal advice request
        let isSubjectAdvice = (requestCount % 4 == 0 || requestCount % 4 == 3)

        var systemPrompt = isSubjectAdvice ? systemPromptSubject : systemPromptPhotographer
        var userPrompt = isSubjectAdvice ? userPromptSubject : userPromptPhotographer

        // Add advice history to avoid repetition
        if !adviceHistory.isEmpty {
            let historyText = adviceHistory.joined(separator: "\", \"")
            let historyNote = "\n\nPrevious advice given (do NOT repeat these): \"\(historyText)\""
            userPrompt += historyNote
        }

        print("Request #\(requestCount): Using \(isSubjectAdvice ? "subject" : "photographer") prompt with \(adviceHistory.count) history items")

        let advice = try await requestAdvice(image: image, systemPrompt: systemPrompt, userPrompt: userPrompt)

        // Add to history and keep only last 5
        adviceHistory.append(advice)
        if adviceHistory.count > maxHistoryCount {
            adviceHistory.removeFirst()
        }

        lastAdvice = advice
        print("Advice history updated: \(adviceHistory)")

        return (advice: advice, nextAdvice: nil, isCheckMode: false, forceOk: false)
    }

    private func requestAdvice(image: UIImage, systemPrompt: String, userPrompt: String) async throws -> String {
        guard let imageData = image.jpegData(compressionQuality: 0.75) else {
            throw OpenAIError.invalidImage
        }

        let base64Image = imageData.base64EncodedString()
        let imageURL = "data:image/jpeg;base64,\(base64Image)"

        let requestBody: [String: Any] = [
            "model": currentModel,
            "messages": [
                [
                    "role": "system",
                    "content": systemPrompt
                ],
                [
                    "role": "user",
                    "content": [
                        [
                            "type": "text",
                            "text": userPrompt
                        ],
                        [
                            "type": "image_url",
                            "image_url": [
                                "url": imageURL
                            ]
                        ]
                    ]
                ]
            ],
            "response_format": [
                "type": "json_schema",
                "json_schema": [
                    "name": "advice",
                    "strict": true,
                    "schema": [
                        "type": "object",
                        "properties": [
                            "utterance": [
                                "type": "string"
                            ]
                        ],
                        "required": ["utterance"],
                        "additionalProperties": false
                    ]
                ]
            ],
            "max_tokens": 100
        ]

        guard let jsonData = try? JSONSerialization.data(withJSONObject: requestBody) else {
            throw OpenAIError.encodingFailed
        }

        var request = URLRequest(url: URL(string: endpoint)!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = jsonData
        request.timeoutInterval = 30

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw OpenAIError.invalidResponse
        }

        guard httpResponse.statusCode == 200 else {
            if let errorString = String(data: data, encoding: .utf8) {
                print("OpenAI API Error: \(errorString)")
            }
            throw OpenAIError.apiError(statusCode: httpResponse.statusCode)
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let firstChoice = choices.first,
              let message = firstChoice["message"] as? [String: Any],
              let content = message["content"] as? String else {
            print("Failed to parse response structure")
            if let jsonString = String(data: data, encoding: .utf8) {
                print("Response data: \(jsonString)")
            }
            throw OpenAIError.decodingFailed
        }

        print("Received content: \(content)")

        // Parse the JSON content string
        guard let contentData = content.data(using: .utf8),
              let adviceResponse = try? JSONDecoder().decode(OpenAIAdviceResponse.self, from: contentData) else {
            print("Failed to decode advice response from content: \(content)")
            throw OpenAIError.decodingFailed
        }

        return adviceResponse.utterance
    }

    private func checkPreviousAdvice(image: UIImage, previousAdvice: String) async throws -> (status: String, message: String) {
        let checkPrompt = """
Previous advice: "\(previousAdvice)"

Check if the advice was followed. Be LENIENT - any improvement = "ok". No visible change = "not_yet".

Return brief encouraging message (2-4 words) if ok, or repeat the advice if not_yet.
"""

        guard let imageData = image.jpegData(compressionQuality: 0.75) else {
            throw OpenAIError.invalidImage
        }

        let base64Image = imageData.base64EncodedString()
        let imageURL = "data:image/jpeg;base64,\(base64Image)"

        let requestBody: [String: Any] = [
            "model": currentModel,
            "messages": [
                [
                    "role": "user",
                    "content": [
                        [
                            "type": "text",
                            "text": checkPrompt
                        ],
                        [
                            "type": "image_url",
                            "image_url": [
                                "url": imageURL
                            ]
                        ]
                    ]
                ]
            ],
            "response_format": [
                "type": "json_schema",
                "json_schema": [
                    "name": "check_result",
                    "strict": true,
                    "schema": [
                        "type": "object",
                        "properties": [
                            "status": [
                                "type": "string",
                                "enum": ["ok", "not_yet"]
                            ],
                            "message": [
                                "type": "string"
                            ]
                        ],
                        "required": ["status", "message"],
                        "additionalProperties": false
                    ]
                ]
            ],
            "max_tokens": 50
        ]

        guard let jsonData = try? JSONSerialization.data(withJSONObject: requestBody) else {
            throw OpenAIError.encodingFailed
        }

        var request = URLRequest(url: URL(string: endpoint)!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = jsonData
        request.timeoutInterval = 30

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            throw OpenAIError.apiError(statusCode: (response as? HTTPURLResponse)?.statusCode ?? 0)
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let firstChoice = choices.first,
              let message = firstChoice["message"] as? [String: Any],
              let content = message["content"] as? String else {
            print("Failed to parse check response structure")
            if let jsonString = String(data: data, encoding: .utf8) {
                print("Check response data: \(jsonString)")
            }
            throw OpenAIError.decodingFailed
        }

        print("Check received content: \(content)")

        guard let contentData = content.data(using: .utf8),
              let checkResponse = try? JSONDecoder().decode(OpenAICheckResponse.self, from: contentData) else {
            print("Failed to decode check response from content: \(content)")
            throw OpenAIError.decodingFailed
        }

        print("Check result: \(checkResponse.status) - \(checkResponse.message ?? "")")

        return (status: checkResponse.status, message: checkResponse.message ?? "Good job")
    }
}

enum OpenAIError: Error {
    case invalidImage
    case encodingFailed
    case decodingFailed
    case invalidResponse
    case apiError(statusCode: Int)
}
