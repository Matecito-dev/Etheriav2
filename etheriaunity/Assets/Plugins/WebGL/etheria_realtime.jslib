mergeInto(LibraryManager.library, {
  EtheriaRealtimeConnect: function (urlPtr, gameObjectPtr, authJsonPtr) {
    var url = UTF8ToString(urlPtr);
    var gameObjectName = UTF8ToString(gameObjectPtr);
    var authJson = UTF8ToString(authJsonPtr);
    var previous = window.__etheriaRealtimeSocket;

    if (previous && previous.socket) {
      previous.socket.onopen = null;
      previous.socket.onmessage = null;
      previous.socket.onerror = null;
      previous.socket.onclose = null;
      try { previous.socket.close(1000, "replaced"); } catch (_) { }
    }

    if (typeof WebSocket === "undefined") {
      SendMessage(gameObjectName, "OnRealtimeSocketError", "Este navegador no admite WebSocket.");
      return;
    }

    var state = { socket: null, gameObjectName: gameObjectName };
    window.__etheriaRealtimeSocket = state;
    var isCurrent = function () { return window.__etheriaRealtimeSocket === state; };

    try {
      state.socket = new WebSocket(url);
      state.socket.onopen = function () {
        if (!isCurrent()) return;
        try {
          state.socket.send(authJson);
          SendMessage(gameObjectName, "OnRealtimeSocketOpened", "open");
        } catch (error) {
          SendMessage(gameObjectName, "OnRealtimeSocketError", String(error && error.message || error));
          try { state.socket.close(); } catch (_) { }
        }
      };
      state.socket.onmessage = function (event) {
        if (!isCurrent()) return;
        if (typeof event.data !== "string") {
          SendMessage(gameObjectName, "OnRealtimeSocketError", "El gateway envió un mensaje no textual.");
          try { state.socket.close(1003, "text frames required"); } catch (_) { }
          return;
        }
        if (event.data.length > 131072) {
          SendMessage(gameObjectName, "OnRealtimeSocketError", "El gateway envió un mensaje demasiado grande.");
          try { state.socket.close(1009, "message too large"); } catch (_) { }
          return;
        }
        SendMessage(gameObjectName, "OnRealtimeSocketMessage", event.data);
      };
      state.socket.onerror = function () {
        if (isCurrent()) SendMessage(gameObjectName, "OnRealtimeSocketError", "Falló la conexión en vivo del navegador.");
      };
      state.socket.onclose = function () {
        if (!isCurrent()) return;
        SendMessage(gameObjectName, "OnRealtimeSocketClosed", "closed");
        window.__etheriaRealtimeSocket = null;
      };
    } catch (error) {
      if (isCurrent()) {
        window.__etheriaRealtimeSocket = null;
        SendMessage(gameObjectName, "OnRealtimeSocketError", String(error && error.message || error));
      }
    }
  },

  EtheriaRealtimeSend: function (textPtr) {
    var state = window.__etheriaRealtimeSocket;
    if (!state || !state.socket || state.socket.readyState !== WebSocket.OPEN) return 0;
    try {
      state.socket.send(UTF8ToString(textPtr));
      return 1;
    } catch (_) {
      return 0;
    }
  },

  EtheriaRealtimeClose: function () {
    var state = window.__etheriaRealtimeSocket;
    if (!state) return;
    window.__etheriaRealtimeSocket = null;
    if (!state.socket) return;
    state.socket.onopen = null;
    state.socket.onmessage = null;
    state.socket.onerror = null;
    state.socket.onclose = null;
    try { state.socket.close(1000, "client closed"); } catch (_) { }
  }
});
