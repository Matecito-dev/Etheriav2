using Etheria.Runtime.Models;
using NUnit.Framework;
using UnityEngine;

namespace Etheria.Tests.Chat
{
    public sealed class RealtimeContractTests
    {
        [Test]
        public void TicketRequestIsScopedToTheCurrentCityAndWorld()
        {
            var body = JsonUtility.ToJson(new RealtimeTicketRequestDto
            {
                cityId = "city-1",
                worldId = "world-7",
            });

            StringAssert.Contains("\"cityId\":\"city-1\"", body);
            StringAssert.Contains("\"worldId\":\"world-7\"", body);
        }

        [Test]
        public void AuthHandshakeUsesTheSingleUseTicketAndKeepsCursorAsText()
        {
            var body = JsonUtility.ToJson(new RealtimeAuthRequestDto
            {
                type = "AUTH",
                ticket = "single-use-ticket",
                lastEventId = "9223372036854775807",
            });

            StringAssert.Contains("\"type\":\"AUTH\"", body);
            StringAssert.Contains("\"ticket\":\"single-use-ticket\"", body);
            StringAssert.Contains("\"lastEventId\":\"9223372036854775807\"", body);
            StringAssert.DoesNotContain("cookie", body);
        }

        [Test]
        public void GatewayEnvelopePreservesStringEventCursorAndChatEventType()
        {
            const string json = "{\"type\":\"EVENT\",\"eventId\":\"9223372036854775807\",\"eventType\":\"CHAT_MESSAGE_CREATED\",\"worldId\":\"world-7\",\"data\":{\"message\":{\"message\":\"Hola\"}}}";
            var message = JsonUtility.FromJson<RealtimeGatewayMessageDto>(json);

            Assert.IsNotNull(message);
            Assert.AreEqual("EVENT", message.type);
            Assert.AreEqual("9223372036854775807", message.eventId);
            Assert.AreEqual("CHAT_MESSAGE_CREATED", message.eventType);
            Assert.AreEqual("world-7", message.worldId);
        }

        [Test]
        public void CoordinateShareKeepsWorldAndStrategicCoordinatesInTheRequest()
        {
            var body = JsonUtility.ToJson(new ChatSendMessageRequestDto
            {
                channel = "GLOBAL",
                message = "Ubicación compartida",
                clientMessageId = "coordinate-share-1",
                messageKind = "COORDINATE",
                coordinate = new ChatCoordinateDto { worldId = "world-7", x = 123.5f, y = -89f },
            });

            StringAssert.Contains("\"messageKind\":\"COORDINATE\"", body);
            StringAssert.Contains("\"worldId\":\"world-7\"", body);
            StringAssert.Contains("\"x\":123.5", body);
            StringAssert.Contains("\"y\":-89", body);
        }

        [Test]
        public void PrivateReportShareUsesAReportReferenceInsteadOfEmbeddingTheReport()
        {
            var body = JsonUtility.ToJson(new ChatSendPrivateMessageRequestDto
            {
                channel = "PRIVATE",
                message = "Informe compartido",
                conversationId = "conversation-1",
                clientMessageId = "report-share-1",
                messageKind = "REPORT",
                reportId = "report-1",
            });

            StringAssert.Contains("\"messageKind\":\"REPORT\"", body);
            StringAssert.Contains("\"reportId\":\"report-1\"", body);
            StringAssert.DoesNotContain("payload", body);
        }

        [Test]
        public void SharedCoordinateMessageRetainsTheReferenceNeededToFocusTheWorldMap()
        {
            const string json = "{\"id\":\"message-1\",\"messageKind\":\"COORDINATE\",\"sharedReference\":{\"kind\":\"COORDINATE\",\"worldId\":\"world-7\",\"x\":123.5,\"y\":-89}}";
            var message = JsonUtility.FromJson<ChatMessageDto>(json);

            Assert.IsNotNull(message);
            Assert.IsNotNull(message.sharedReference);
            Assert.AreEqual("COORDINATE", message.sharedReference.kind);
            Assert.AreEqual("world-7", message.sharedReference.worldId);
            Assert.AreEqual(123.5f, message.sharedReference.x);
            Assert.AreEqual(-89f, message.sharedReference.y);
        }
    }
}
