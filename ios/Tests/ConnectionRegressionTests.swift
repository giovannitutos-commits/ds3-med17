import XCTest
@testable import FrenchDiag
final class ConnectionRegressionTests:XCTestCase {
    @MainActor func testMissingBLESelectionOpensPickerInsteadOfError(){
        let model=Dashboard();model.prefs.transport="BLE";model.prefs.bleID=""
        model.connect()
        XCTAssertTrue(model.showBLEPicker)
        XCTAssertFalse(model.connecting)
        XCTAssertNil(model.error)
    }
    func testCANHeaderAndSingleFrame(){XCTAssertEqual(Decoder.pid("7E8 04 41 0C 27 10 00 00 00>","0C"),2500);XCTAssertEqual(Decoder.pid("7E804410C2710000000>","0C"),2500)}
    func testPIDPrefersEngineAndSkipsTruncatedReplies(){XCTAssertEqual(Decoder.pid("7E9 04 41 0C 00 00 00 00 00\r7E8 04 41 0C 27 10 00 00 00>","0C"),2500);XCTAssertEqual(Decoder.pid("410C27\r410C2710>","0C"),2500)}
    func testCompactHeadersWithDLC(){XCTAssertEqual(Decoder.pid("7E8804410C2710000000>","0C"),2500);XCTAssertEqual(Decoder.pid("18DAF110804410C2710000000>","0C"),2500)}
    func test29BitAndDLC(){XCTAssertEqual(Decoder.pid("18DAF110 8 04 41 0C 27 10 00 00 00>","0C"),2500)}
    func testSupportedUnionIncludesEngineEvenWhenTCUAnswersFirst(){let raw="7E9 06 41 00 00 00 00 01 00\r7E8 06 41 00 08 18 00 00 00>";let ids=Decoder.supported(raw,base:0);XCTAssertTrue(ids?.contains("0C")==true);XCTAssertTrue(ids?.contains("05")==true);XCTAssertTrue(ids?.contains("20")==true)}
    func testISOTPSeparatesSendersAndRejectsTruncation(){let frames="7E8 10 0A 62 F1 90 01 02 03\r7E9 03 41 05 80 00 00 00 00\r7E8 21 04 05 06 07 00 00 00>";XCTAssertTrue(Decoder.messages(frames).contains("62F19001020304050607"));XCTAssertEqual(Decoder.messages("7E8 10 0A 62 F1 90 01 02 03>"),[]);XCTAssertEqual(Decoder.messages("7E8 10 0A 62 F1 90 01 02 03\r7E8 22 04 05 06 07 00 00 00>"),[])}
    func testStandardNamesAndAllSensorsRemainAvailable(){XCTAssertEqual(Catalog.generic.usable.first{$0.label=="0C"}?.title,"Rotação");XCTAssertTrue(Catalog.generic.usable.contains{$0.label=="33"});XCTAssertGreaterThan(Catalog.generic.usable.count,11)}
    @MainActor func testMissingReplyDoesNotEraseLastValue()async{let model=Dashboard();let p=Catalog.generic.usable[0];let date=Date().addingTimeInterval(-30);model.publish(p,Reading(value:1234,display:"1234",at:date));model.publish(p,nil);XCTAssertEqual(model.readings[p.label]?.value,1234);XCTAssertEqual(model.readings[p.label]?.at,date);XCTAssertTrue(model.unavailable.contains(p.label));XCTAssertNil(model.fresh(p.label));XCTAssertEqual(model.display(p,model.readings[p.label]).0,"1234")}
    func testNoExtraDockPlaceholders(){let prefs=ExperiencePreferences();XCTAssertEqual(prefs.shortcuts,[0,1,2,3,4]);XCTAssertEqual(DockDestination.all.map{$0.title},["Painel","Cluster","Diagnóstico","Oficina","Registros"])}
    @MainActor func testClusterOrientationsDoNotChangeEachOther()async{let model=Dashboard();let original=model.clusterItems(false);let old=model.experience;defer{model.experience=old;model.save()};model.setCluster([CanvasItem(key:"0C",x:0.3,y:0.4,size:0.2)],true);XCTAssertEqual(model.clusterItems(false),original)}
}
@MainActor final class OptionalTimeoutLink:ELMCommands {
    var calls:[(String,Bool)]=[]
    func command(_ command:String,timeout:Double,recoverTimeout:Bool)async throws->String{
        calls.append((command,recoverTimeout))
        if command.hasPrefix("AT"){return "OK>"}
        if recoverTimeout{return "STOPPED>"}
        throw AppError("Timeout fixture")
    }
}
final class ManualECURegressionTests:XCTestCase {
    @MainActor func testManualIdentificationStopsAfterOneOptionalQuery()async throws{
        let link=OptionalTimeoutLink();let session=PSASession(link,try Catalog());session.last=Date()
        let detected=try await session.identify(maximumQueries:1)
        XCTAssertNil(detected);XCTAssertEqual(link.calls.map{$0.0},["2180"]);XCTAssertTrue(link.calls.allSatisfy{$0.1})
        // A missing identification frame must not close a manual-profile telemetry session.
        let raw=try await session.request("21C18001",timeout:1)
        XCTAssertEqual(raw,"STOPPED>");XCTAssertEqual(link.calls.last?.0,"21C18001")
    }
    @MainActor func testOptionalSessionCommandsRecoverTheirPrompt()async throws {
        let link=OptionalTimeoutLink();let session=PSASession(link,try Catalog())
        try await session.setup(category:0,protocolName:"CAN")
        XCTAssertTrue(link.calls.filter{!$0.0.hasPrefix("AT")}.allSatisfy{$0.1})
    }
}
