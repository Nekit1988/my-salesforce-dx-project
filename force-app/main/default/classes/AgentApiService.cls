/**
 * Client for the Salesforce Agentforce Agent API (einstein/ai-agent/v1).
 *              Starts/ends agent sessions and exchanges text messages via the
 *              `AgentAPI` Named Credential. All methods are static and stateless.
 */
public with sharing class AgentApiService {
  /**
   * Signals a non-2xx response or an unparsable payload from the Agent API.
   */
  public class AgentApiException extends Exception {
  }

  private class AgentSessionResponse {
    String sessionId;
  }

  private class AgentMessagesResponse {
    List<AgentMessageEntry> messages;
  }

  private class AgentMessageEntry {
    String type;
    String message;
  }

  private static final String CONTENT_TYPE_HEADER = 'Content-Type';
  private static final String CONTENT_TYPE_JSON = 'application/json';
  private static final Integer CALLOUT_TIMEOUT_MS = 120000;
  private static final String INFORM_TYPE = 'Inform';

  /**
   * Starts a new Agent API session for the given agent and Experience/Org domain.
   * @param agentId The Agentforce agent Id (e.g. 0Xx...)
   * @param domainUrl The org/Experience domain used as the agent instance endpoint
   * @return The sessionId returned by the Agent API
   * @throws AgentApiException when the callout does not return 200/201 or the body has no sessionId
   * @example
   * String sessionId = AgentApiService.startSession('0XxAgentId', 'https://example.my.salesforce.com');
   */
  public static String startSession(String agentId, String domainUrl) {
    Map<String, Object> requestBody = new Map<String, Object>{
      'externalSessionKey' => Uuid.randomUuid().toString(),
      'instanceConfig' => new Map<String, Object>{ 'endpoint' => domainUrl },
      'streamingCapabilities' => new Map<String, Object>{
        'chunkTypes' => new List<String>{ 'Text' }
      },
      'bypassUser' => true
    };

    HttpRequest req = new HttpRequest();
    req.setEndpoint(
      'callout:AgentAPI/einstein/ai-agent/v1/agents/' + agentId + '/sessions'
    );
    req.setMethod('POST');
    req.setHeader(CONTENT_TYPE_HEADER, CONTENT_TYPE_JSON);
    req.setBody(JSON.serialize(requestBody));
    req.setTimeout(CALLOUT_TIMEOUT_MS);

    HttpResponse res = new Http().send(req);
    if (!isSuccess(res.getStatusCode())) {
      throw new AgentApiException(
        'Agent API startSession failed with status ' +
          res.getStatusCode() +
          ': ' +
          res.getBody()
      );
    }

    AgentSessionResponse parsed = (AgentSessionResponse) JSON.deserialize(
      res.getBody(),
      AgentSessionResponse.class
    );
    if (parsed == null || String.isBlank(parsed.sessionId)) {
      throw new AgentApiException(
        'Agent API startSession response missing sessionId: ' + res.getBody()
      );
    }
    return parsed.sessionId;
  }

  /**
   * Sends a text message on an existing Agent API session and returns the agent's reply.
   * @param sessionId The active Agent API session Id
   * @param text The user-provided message text
   * @param sequenceId The 1-based sequence number of this message within the session
   * @return The concatenated text of all `Inform` messages, or the first message's text as a fallback
   * @throws AgentApiException when the callout does not return 200/201
   * @example
   * String reply = AgentApiService.sendMessage(sessionId, 'Hello', 1);
   */
  public static String sendMessage(
    String sessionId,
    String text,
    Integer sequenceId
  ) {
    Map<String, Object> requestBody = new Map<String, Object>{
      'message' => new Map<String, Object>{
        'sequenceId' => sequenceId,
        'type' => 'Text',
        'text' => text
      }
    };

    HttpRequest req = new HttpRequest();
    req.setEndpoint(
      'callout:AgentAPI/einstein/ai-agent/v1/sessions/' +
        sessionId +
        '/messages'
    );
    req.setMethod('POST');
    req.setHeader(CONTENT_TYPE_HEADER, CONTENT_TYPE_JSON);
    req.setBody(JSON.serialize(requestBody));
    req.setTimeout(CALLOUT_TIMEOUT_MS);

    HttpResponse res = new Http().send(req);
    if (!isSuccess(res.getStatusCode())) {
      throw new AgentApiException(
        'Agent API sendMessage failed with status ' +
          res.getStatusCode() +
          ': ' +
          res.getBody()
      );
    }

    return extractReply(res.getBody());
  }

  /**
   * Ends an existing Agent API session. Best-effort: non-2xx responses and callout
   * failures are logged but never thrown, so the caller can always proceed.
   * @param sessionId The Agent API session Id to end
   */
  public static void endSession(String sessionId) {
    HttpRequest req = new HttpRequest();
    req.setEndpoint(
      'callout:AgentAPI/einstein/ai-agent/v1/sessions/' + sessionId
    );
    req.setMethod('DELETE');
    req.setHeader('x-session-end-reason', 'UserRequest');
    req.setTimeout(CALLOUT_TIMEOUT_MS);

    try {
      HttpResponse res = new Http().send(req);
      if (!isSuccess(res.getStatusCode())) {
        System.debug(
          LoggingLevel.WARN,
          'AgentApiService.endSession non-2xx status ' +
            res.getStatusCode() +
            ': ' +
            res.getBody()
        );
      }
    } catch (Exception e) {
      System.debug(
        LoggingLevel.WARN,
        'AgentApiService.endSession callout failed: ' + e.getMessage()
      );
    }
  }

  private static String extractReply(String jsonBody) {
    AgentMessagesResponse parsed = (AgentMessagesResponse) JSON.deserialize(
      jsonBody,
      AgentMessagesResponse.class
    );
    if (
      parsed == null ||
      parsed.messages == null ||
      parsed.messages.isEmpty()
    ) {
      return '';
    }

    List<String> informTexts = new List<String>();
    for (AgentMessageEntry entry : parsed.messages) {
      if (entry.type == INFORM_TYPE) {
        informTexts.add(entry.message);
      }
    }

    if (!informTexts.isEmpty()) {
      return String.join(informTexts, '\n');
    }

    String firstMessage = parsed.messages[0].message;
    return firstMessage == null ? '' : firstMessage;
  }

  private static Boolean isSuccess(Integer statusCode) {
    return statusCode >= 200 && statusCode < 300;
  }
}
