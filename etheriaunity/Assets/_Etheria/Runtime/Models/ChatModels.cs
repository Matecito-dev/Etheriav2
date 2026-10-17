using System;

namespace Etheria.Runtime.Models
{
    [Serializable] public sealed class RealtimeTicketRequestDto
    {
        public string cityId;
        public string worldId;
    }

    [Serializable] public sealed class RealtimeTicketResponseDto
    {
        public string ticket;
        public string expiresAt;
        public int expiresInMs;
    }

    [Serializable] public sealed class RealtimeAuthRequestDto
    {
        public string type;
        public string ticket;
        public string lastEventId;
    }

    [Serializable] public sealed class RealtimeGatewayMessageDto
    {
        public string type;
        public string eventId;
        public string eventType;
        public string worldId;
        public string cityId;
        public string regionKey;
        public string occurredAt;
        public string latestEventId;
        public string reason;
    }

    [Serializable] public sealed class ChatUnreadSummaryDto
    {
        public string worldId;
        public string cityId;
        public ChatUnreadCountsDto unread;
    }

    [Serializable] public sealed class ChatUnreadCountsDto
    {
        public int chat;
        public int globalChat;
        public int allianceChat;
        public int privateChat;
    }

    [Serializable] public sealed class ChatPlayersResponseDto { public ChatPlayerDto[] players; }
    [Serializable] public sealed class ChatPlayerDto
    {
        public string id;
        public string name;
    }

    [Serializable] public sealed class ChatConversationsResponseDto
    {
        public string worldId;
        public ChatConversationDto[] conversations;
    }

    [Serializable] public sealed class ChatConversationCreateResponseDto
    {
        public string worldId;
        public ChatConversationDto conversation;
    }

    [Serializable] public sealed class ChatConversationDto
    {
        public string id;
        public string worldId;
        public string participantUserId;
        public string participantName;
        public int unreadCount;
        public ChatMessageDto lastMessage;
    }

    [Serializable] public sealed class ChatMessagesResponseDto
    {
        public ChatMessageDto[] messages;
        public string allianceId;
        public ChatConversationDto conversation;
        public bool hasMore;
        public string nextCursor;
    }

    [Serializable] public sealed class ChatSendMessageRequestDto
    {
        public string channel;
        public string message;
        public string clientMessageId;
        public string messageKind;
        public ChatCoordinateDto coordinate;
        public string reportId;
    }

    [Serializable] public sealed class ChatSendPrivateMessageRequestDto
    {
        public string channel;
        public string message;
        public string conversationId;
        public string clientMessageId;
        public string messageKind;
        public ChatCoordinateDto coordinate;
        public string reportId;
    }

    [Serializable] public sealed class ChatCoordinateDto
    {
        public string worldId;
        public float x;
        public float y;
    }

    [Serializable] public sealed class ChatReactionRequestDto { public string reaction; }
    [Serializable] public sealed class ChatReportRequestDto { public string reason; public string details; }

    [Serializable] public sealed class ChatGameReportsResponseDto { public ChatGameReportDto[] reports; }
    [Serializable] public sealed class ChatGameReportDto
    {
        public string id;
        public string cityId;
        public string type;
        public string title;
        public string summary;
        public string createdAt;
    }

    [Serializable] public sealed class ChatSharedReportResponseDto { public ChatSharedReportDto report; }
    [Serializable] public sealed class ChatSharedReportDto
    {
        public string id;
        public string type;
        public string title;
        public string summary;
        public string createdAt;
    }

    [Serializable] public sealed class ChatPinsResponseDto
    {
        public string allianceId;
        public ChatPinnedMessageDto[] pins;
    }

    [Serializable] public sealed class ChatBlocksResponseDto { public ChatBlockDto[] blocks; }
    [Serializable] public sealed class ChatBlockDto
    {
        public string blockedUserId;
        public string blockedName;
        public string createdAt;
    }

    [Serializable] public sealed class ChatPinnedMessageDto
    {
        public string id;
        public string messageId;
        public ChatMessageDto message;
    }

    [Serializable] public sealed class ChatSendMessageResponseDto { public ChatMessageDto message; }

    [Serializable] public sealed class ChatReadRequestDto
    {
        public string channel;
        public string messageId;
    }

    [Serializable] public sealed class ChatPrivateReadRequestDto
    {
        public string channel;
        public string messageId;
        public string conversationId;
    }

    [Serializable] public sealed class ChatMessageDto
    {
        public string id;
        public string worldId;
        public string channel;
        public string allianceId;
        public string senderUserId;
        public string recipientUserId;
        public string senderName;
        public string message;
        public string messageKind;
        public string conversationId;
        public string clientMessageId;
        public string createdAt;
        public bool pinned;
        public ChatReactionDto[] reactions;
        public ChatSharedReferenceDto sharedReference;
    }

    [Serializable] public sealed class ChatSharedReferenceDto
    {
        public string kind;
        public string worldId;
        public float x;
        public float y;
        public string grantId;
        public string reportId;
        public string activityType;
    }

    [Serializable] public sealed class ChatReactionDto
    {
        public string reaction;
        public int count;
        public bool mine;
    }

    [Serializable] public sealed class ChatErrorDto
    {
        public string error;
        public string reason;
        public string mutedUntil;
    }
}
