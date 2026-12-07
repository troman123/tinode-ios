//
//  TinodeSDKTests.swift
//  TinodeSDKTests
//
//  Copyright © 2019 Tinode. All rights reserved.
//  Modified 2026: P005/P006 regression tests.
//

import XCTest
@testable import TinodeSDK

class TinodeSDKTests: XCTestCase {

    func testP005WebSocketDefaultMaximumMessageSizeIs2MiB() {
        XCTAssertEqual(WebSocket.defaultMaximumMessageSize, 2 * 1024 * 1024)
        let ws = WebSocket(timeout: 5.0, delegate: nil)
        XCTAssertEqual(ws.maximumMessageSize, 2 * 1024 * 1024)
    }

    func testP006DecodeStructuredMetaDelWithEntriesAndPagination() throws {
        let json = """
        {
          "meta": {
            "id": "m1",
            "topic": "usrPeer",
            "del": {
              "clear": 5,
              "delseq": [{"low": 100, "hi": 102}],
              "entries": [
                {
                  "delid": 5,
                  "hard": true,
                  "actor": "usrAlice",
                  "root_seq": 100,
                  "delseq": [{"low": 100, "hi": 102}]
                },
                {
                  "delid": 6,
                  "hard": false,
                  "delseq": [{"low": 105}]
                }
              ],
              "has_more": true,
              "server_del": 12
            }
          }
        }
        """
        let msg = try Tinode.jsonDecoder.decode(ServerMessage.self, from: Data(json.utf8))
        let del = try XCTUnwrap(msg.meta?.del)
        XCTAssertEqual(del.clear, 5)
        XCTAssertEqual(del.hasMore, true)
        XCTAssertEqual(del.serverDel, 12)
        XCTAssertEqual(del.entries?.count, 2)
        XCTAssertEqual(del.entries?[0].delid, 5)
        XCTAssertEqual(del.entries?[0].hard, true)
        XCTAssertEqual(del.entries?[0].actor, "usrAlice")
        XCTAssertEqual(del.entries?[0].rootSeq, 100)
        XCTAssertEqual(del.entries?[0].delseq?.count, 1)
        XCTAssertEqual(del.entries?[0].delseq?[0].lower, 100)
        XCTAssertEqual(del.entries?[0].delseq?[0].upper, 102)
        XCTAssertEqual(del.entries?[1].hard, false)
        XCTAssertNil(del.entries?[1].actor)
    }

    func testP006DecodePresDelWithHardRootSeqAndActor() throws {
        let json = """
        {
          "pres": {
            "topic": "usrPeer",
            "what": "del",
            "clear": 54,
            "delseq": [{"low": 100, "hi": 102}],
            "hard": true,
            "root_seq": 100,
            "act": "usrAlice"
          }
        }
        """
        let msg = try Tinode.jsonDecoder.decode(ServerMessage.self, from: Data(json.utf8))
        let pres = try XCTUnwrap(msg.pres)
        XCTAssertEqual(pres.what, "del")
        XCTAssertEqual(pres.clear, 54)
        XCTAssertEqual(pres.hard, true)
        XCTAssertEqual(pres.rootSeq, 100)
        XCTAssertEqual(pres.act, "usrAlice")
        XCTAssertEqual(pres.delseq?.count, 1)
        XCTAssertEqual(pres.delseq?[0].lower, 100)
        XCTAssertEqual(pres.delseq?[0].upper, 102)
    }

    func testP006DecodeCtrl304AuthoritativeRecallAnd204DelParam() throws {
        let ctrl304JSON = """
        {
          "ctrl": {
            "id": "d1",
            "topic": "usrPeer",
            "code": 304,
            "text": "not modified",
            "ts": "2026-12-06T12:00:00.000Z",
            "params": {
              "del": 9,
              "delseq": [{"low": 100, "hi": 102}],
              "root_seq": 100,
              "actor": "usrAlice"
            }
          }
        }
        """
        let msg304 = try Tinode.jsonDecoder.decode(ServerMessage.self, from: Data(ctrl304JSON.utf8))
        let ctrl304 = try XCTUnwrap(msg304.ctrl)
        XCTAssertEqual(ctrl304.code, ServerMessage.kStatusNotModified)
        XCTAssertEqual(ctrl304.delIdParam, 9)
        XCTAssertEqual(ctrl304.rootSeqParam, 100)
        XCTAssertEqual(ctrl304.actorParam, "usrAlice")
        XCTAssertEqual(ctrl304.delSeqParam?.count, 1)
        XCTAssertEqual(ctrl304.delSeqParam?[0].lower, 100)
        XCTAssertEqual(ctrl304.delSeqParam?[0].upper, 102)

        let ctrl204JSON = """
        {
          "ctrl": {
            "id": "d2",
            "topic": "usrPeer",
            "code": 204,
            "text": "no content",
            "ts": "2026-12-06T12:00:01.000Z",
            "params": {
              "what": "del",
              "del": 12
            }
          }
        }
        """
        let msg204 = try Tinode.jsonDecoder.decode(ServerMessage.self, from: Data(ctrl204JSON.utf8))
        let ctrl204 = try XCTUnwrap(msg204.ctrl)
        XCTAssertEqual(ctrl204.code, ServerMessage.kStatusNoContent)
        XCTAssertEqual(ctrl204.getStringParam(for: "what"), "del")
        XCTAssertEqual(ctrl204.delIdParam, 12)
    }

    func testP006FloatServerLimitParsingForMsgDelAge() throws {
        let json = """
        {
          "msgDelAge": 120.5,
          "maxMessageSize": 524288
        }
        """
        let params = try JSONDecoder().decode([String: JSONValue].self, from: Data(json.utf8))
        XCTAssertEqual(params[Tinode.kMessageDeleteAge]?.asDouble(), 120.5)
        XCTAssertEqual(params[Tinode.kMessageDeleteAge]?.asInt64(), 120)
        XCTAssertEqual(params[Tinode.kMaxMessageSize]?.asInt64(), 524_288)
    }

    func testP006ContiguousMaxDelOnOutOfOrderPresDelAndHardDeleteNotQueued() {
        let store = SpyStorage()
        let tinode = Tinode(for: "test-agent", authenticateWith: "test-key", persistDataIn: store)
        let topic = DefaultComTopic(tinode: tinode, name: "usrPeer", l: nil)
        topic.maxDel = 50
        topic.clear = 50

        // Out-of-order pres.del (54 while maxDel == 50) must NOT advance maxDel.
        let presGap = MsgServerPres()
        presGap.topic = "usrPeer"
        presGap.what = "del"
        presGap.clear = 54
        presGap.hard = true
        presGap.rootSeq = 100
        presGap.act = "usrAlice"
        presGap.delseq = [MsgRange(low: 100, hi: 102)]
        topic.routePres(pres: presGap)

        XCTAssertEqual(topic.clear, 54)
        XCTAssertEqual(topic.maxDel, 50, "Out-of-order pres.del must not jump maxDel over gaps")
        XCTAssertEqual(store.presDeleteCalls, 1)

        // Contiguous pres.del (51 while maxDel == 50) advances maxDel to 51.
        let presContiguous = MsgServerPres()
        presContiguous.topic = "usrPeer"
        presContiguous.what = "del"
        presContiguous.clear = 51
        presContiguous.hard = true
        presContiguous.delseq = [MsgRange(id: 90)]
        topic.routePres(pres: presContiguous)
        XCTAssertEqual(topic.maxDel, 51)

        // Hard delete while offline must NOT call msgMarkToDelete.
        _ = topic.delMessage(id: 105, hard: true)
        XCTAssertEqual(store.markHardDeleteCalls, 0, "Hard deletes must never enqueue into pending_message_deletions")

        // Soft delete still preserves upstream queuing.
        _ = topic.delMessage(id: 106, hard: false)
        XCTAssertEqual(store.markSoftDeleteCalls, 1)

        // syncAll must NOT query hard pending deletes.
        _ = topic.syncAll()
        XCTAssertEqual(store.queuedHardDeleteQueries, 0, "syncAll must never replay pending hard deletes")
    }

    func testP006DeletionCursorsAdvanceOnlyAfterStorageSuccessAndRecoverOnRetry() throws {
        final class SpyTopicListener: DefaultTopic.Listener {
            var onDataCalls = 0
            override func onData(data: MsgServerData?) {
                onDataCalls += 1
            }
        }

        let store = SpyStorage()
        let tinode = Tinode(for: "test-agent", authenticateWith: "test-key", persistDataIn: store)
        let listener = SpyTopicListener()
        let topic = DefaultComTopic(tinode: tinode, name: "usrPeer", l: listener)
        topic.clear = 50
        topic.maxDel = 50

        // 1. {meta del}: failed storage commit must preserve maxDel and clear, then recover on retry.
        store.failMetaDel = true
        let metaDelJSON = """
        {
          "meta": {
            "id": "m-fail",
            "topic": "usrPeer",
            "del": {
              "clear": 52,
              "delseq": [{"low": 100, "hi": 102}],
              "entries": [
                {
                  "delid": 51,
                  "hard": true,
                  "actor": "usrAlice",
                  "root_seq": 100,
                  "delseq": [{"low": 100, "hi": 102}]
                }
              ],
              "has_more": false,
              "server_del": 54
            }
          }
        }
        """
        let metaDel = try XCTUnwrap(
            try Tinode.jsonDecoder.decode(ServerMessage.self, from: Data(metaDelJSON.utf8)).meta
        )
        topic.routeMeta(meta: metaDel)
        XCTAssertEqual(store.metaDeleteCalls, 1)
        XCTAssertEqual(topic.maxDel, 50, "Failed meta.del storage commit must not advance maxDel")
        XCTAssertEqual(topic.clear, 50, "Failed meta.del storage commit must not advance clear")
        XCTAssertEqual(listener.onDataCalls, 0)

        store.failMetaDel = false
        topic.routeMeta(meta: metaDel)
        XCTAssertEqual(store.metaDeleteCalls, 2)
        XCTAssertEqual(topic.maxDel, 54)
        XCTAssertEqual(topic.clear, 54)
        XCTAssertEqual(listener.onDataCalls, 1)

        // 2. {pres del}: failed storage commit must preserve maxDel and clear, then recover on retry.
        store.failPresDel = true
        let pres55 = MsgServerPres()
        pres55.topic = "usrPeer"
        pres55.what = "del"
        pres55.clear = 55
        pres55.hard = true
        pres55.rootSeq = 200
        pres55.act = "usrAlice"
        pres55.delseq = [MsgRange(id: 200)]
        topic.routePres(pres: pres55)
        XCTAssertEqual(store.presDeleteCalls, 1)
        XCTAssertEqual(topic.maxDel, 54, "Failed pres.del storage commit must not advance maxDel")
        XCTAssertEqual(topic.clear, 54, "Failed pres.del storage commit must not advance clear")
        XCTAssertEqual(listener.onDataCalls, 1)

        store.failPresDel = false
        topic.routePres(pres: pres55)
        XCTAssertEqual(store.presDeleteCalls, 2)
        XCTAssertEqual(topic.maxDel, 55)
        XCTAssertEqual(topic.clear, 55)
        XCTAssertEqual(listener.onDataCalls, 2)

        // 3. {ctrl} confirmed delete (hard & soft): failed storage commit must preserve cursors, then recover on retry.
        store.failConfirmedDel = true
        let ctrlHardJSON = """
        {
          "ctrl": {
            "id": "d-hard",
            "topic": "usrPeer",
            "code": 200,
            "text": "ok",
            "ts": "2026-12-06T12:00:00.000Z",
            "params": {
              "del": 56,
              "delseq": [{"low": 201}],
              "root_seq": 201,
              "actor": "usrAlice"
            }
          }
        }
        """
        let ctrlHard = try XCTUnwrap(
            try Tinode.jsonDecoder.decode(ServerMessage.self, from: Data(ctrlHardJSON.utf8)).ctrl
        )
        topic.applyConfirmedDelete(ctrl: ctrlHard, requestedRanges: [MsgRange(id: 201)], hard: true)
        XCTAssertEqual(store.confirmedDeleteCalls, 1)
        XCTAssertEqual(topic.maxDel, 55, "Failed confirmed hard delete must not advance maxDel")
        XCTAssertEqual(topic.clear, 55, "Failed confirmed hard delete must not advance clear")

        let ctrlSoftJSON = """
        {
          "ctrl": {
            "id": "d-soft",
            "topic": "usrPeer",
            "code": 200,
            "text": "ok",
            "ts": "2026-12-06T12:00:00.000Z",
            "params": {
              "del": 56
            }
          }
        }
        """
        let ctrlSoft = try XCTUnwrap(
            try Tinode.jsonDecoder.decode(ServerMessage.self, from: Data(ctrlSoftJSON.utf8)).ctrl
        )
        topic.applyConfirmedDelete(ctrl: ctrlSoft, requestedRanges: [MsgRange(id: 202)], hard: false)
        XCTAssertEqual(store.confirmedDeleteCalls, 2)
        XCTAssertEqual(topic.maxDel, 55, "Failed confirmed soft delete must not advance maxDel")
        XCTAssertEqual(topic.clear, 55, "Failed confirmed soft delete must not advance clear")

        store.failConfirmedDel = false
        topic.applyConfirmedDelete(ctrl: ctrlHard, requestedRanges: [MsgRange(id: 201)], hard: true)
        XCTAssertEqual(store.confirmedDeleteCalls, 3)
        XCTAssertEqual(topic.maxDel, 56)
        XCTAssertEqual(topic.clear, 56)
    }
}

private final class SpyStorage: Storage {
    var myUid: String?
    var deviceToken: String?
    var isReady: Bool = true
    var markHardDeleteCalls = 0
    var markSoftDeleteCalls = 0
    var queuedHardDeleteQueries = 0
    var metaDeleteCalls = 0
    var presDeleteCalls = 0
    var confirmedDeleteCalls = 0
    var failMetaDel = false
    var failPresDel = false
    var failConfirmedDel = false

    func logout() {}
    func deleteAccount(_ uid: String) {}
    func setMyUid(uid: String, credMethods: [String]?) {}
    func setTimeAdjustment(adjustment: TimeInterval) {}
    func topicGetAll(from tinode: Tinode?) -> [TopicProto]? { nil }
    func topicGet(from tinode: Tinode?, withName name: String?) -> TopicProto? { nil }
    func topicAdd(topic: TopicProto) -> Int64 { 1 }
    func topicUpdate(topic: TopicProto) -> Bool { true }
    func topicDelete(topic: TopicProto, hard: Bool) -> Bool { true }
    func setRead(topic: TopicProto, read: Int) -> Bool { true }
    func setRecv(topic: TopicProto, recv: Int) -> Bool { true }
    func subAdd(topic: TopicProto, sub: SubscriptionProto) -> Int64 { 1 }
    func subUpdate(topic: TopicProto, sub: SubscriptionProto) -> Bool { true }
    func subNew(topic: TopicProto, sub: SubscriptionProto) -> Int64 { 1 }
    func subDelete(topic: TopicProto, sub: SubscriptionProto) -> Bool { true }
    func getSubscriptions(topic: TopicProto) -> [SubscriptionProto]? { nil }
    func userGet(uid: String) -> UserProto? { nil }
    func userAdd(user: UserProto) -> Int64 { 1 }
    func userUpdate(user: UserProto) -> Bool { true }
    func msgReceived(topic: TopicProto, sub: SubscriptionProto?, msg: MsgServerData?) -> Message? { nil }
    func msgSend(topic: TopicProto, data: Drafty, head: [String: JSONValue]?) -> Message? { nil }
    func msgDraft(topic: TopicProto, data: Drafty, head: [String: JSONValue]?) -> Message? { nil }
    func msgDraftUpdate(topic: TopicProto, dbMessageId: Int64, data: Drafty) -> Bool { true }
    func msgReady(topic: TopicProto, dbMessageId: Int64, data: Drafty) -> Bool { true }
    func msgSyncing(topic: TopicProto, dbMessageId: Int64, sync: Bool) -> Bool { true }
    func msgFailed(topic: TopicProto, dbMessageId: Int64) -> Bool { true }
    func msgPruneFailed(topic: TopicProto) -> Bool { true }
    func msgDiscard(topic: TopicProto, dbMessageId: Int64) -> Bool { true }
    func msgDiscard(topic: TopicProto, seqId: Int) -> Bool { true }
    func msgDelivered(topic: TopicProto, dbMessageId: Int64, timestamp: Date, seq: Int) -> Bool { true }
    func msgMarkToDelete(topic: TopicProto, from idLo: Int, to idHi: Int, markAsHard: Bool) -> Bool {
        if markAsHard { markHardDeleteCalls += 1 } else { markSoftDeleteCalls += 1 }
        return true
    }
    func msgMarkToDelete(topic: TopicProto, ranges: [MsgRange]?, markAsHard: Bool) -> Bool {
        if markAsHard { markHardDeleteCalls += 1 } else { markSoftDeleteCalls += 1 }
        return true
    }
    func msgDelete(topic: TopicProto, delete id: Int, deleteFrom idLo: Int, deleteTo idHi: Int) -> Bool { true }
    func msgDelete(topic: TopicProto, delete id: Int, deleteAllIn ranges: [MsgRange]?) -> Bool { true }
    func msgDelete(topic: TopicProto, del: DelValues) -> Bool {
        metaDeleteCalls += 1
        return !failMetaDel
    }
    func msgDelete(topic: TopicProto, pres: MsgServerPres) -> Bool {
        presDeleteCalls += 1
        return !failPresDel
    }
    func msgDeleteConfirmed(topic: TopicProto, ctrl: MsgServerCtrl, requestedRanges: [MsgRange], hard: Bool) -> Bool {
        confirmedDeleteCalls += 1
        return !failConfirmedDel
    }
    func msgRecvByRemote(sub: SubscriptionProto, recv: Int?) -> Bool { true }
    func msgReadByRemote(sub: SubscriptionProto, read: Int?) -> Bool { true }
    func getCachedMessagesRange(topic: TopicProto) -> MsgRange? { nil }
    func msgIsCached(topic: TopicProto, ranges: [MsgRange]) -> [MsgRange] { [] }
    func getMissingRanges(topic: TopicProto, startFrom: Int, pageSize: Int, newer: Bool) -> [MsgRange] { [] }
    func getMessageById(dbMessageId: Int64) -> Message? { nil }
    func getMessagePreviewById(dbMessageId: Int64) -> Message? { nil }
    func getQueuedMessages(topic: TopicProto) -> [Message]? { nil }
    func getQueuedMessageDeletes(topic: TopicProto, hard: Bool) -> [MsgRange]? {
        if hard { queuedHardDeleteQueries += 1 }
        return nil
    }
    func getLatestMessagePreviews() -> [Message]? { nil }
    func getMessagePage(topic: TopicProto, from: Int, limit: Int, forward: Bool) -> [Message]? { nil }
    func getMessage(fromTopic topic: TopicProto, byEffectiveSeqId seqId: Int) -> Message? { nil }
    func getAllMsgVersions(fromTopic topic: TopicProto, forSeq seqId: Int, limit: Int?) -> [Int]? { nil }
}
