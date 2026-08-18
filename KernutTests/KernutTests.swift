//
//  KernutTests.swift
//  KernutTests
//
//  Created by Marina Cohen on 18/8/2026.
//

import Testing
@testable import Kernut

struct KernutTests {

    @Test func parsesDirectSSOProfile() {
        let config = """
        [profile engineering]
        sso_start_url = https://example.awsapps.com/start
        sso_region = ap-southeast-2
        sso_account_id = 123456789012
        sso_role_name = ReadOnlyAccess
        region = ap-southeast-2
        """
        let profile = AWSConfigParser().profiles(from: config).first
        #expect(profile?.name == "engineering")
        #expect(profile?.accountID == "123456789012")
        #expect(profile?.region == "ap-southeast-2")
        #expect(profile?.isSSO == true)
    }

    @Test func resolvesReusableSSOSessionRegion() {
        let config = """
        [profile admin]
        sso_session = company
        sso_account_id = 424273968603
        sso_role_name = AdministratorAccess

        [sso-session company]
        sso_start_url = https://example.awsapps.com/start
        sso_region = ap-southeast-2
        """
        let profile = AWSConfigParser().profiles(from: config).first
        #expect(profile?.ssoSession == "company")
        #expect(profile?.ssoRegion == "ap-southeast-2")
        #expect(profile?.accountID == "424273968603")
    }

    @Test func ignoresNonProfileSectionsAndComments() {
        let config = """
        # comment
        [default]
        region = us-east-1

        [profile one]
        region = us-east-1
        """
        let profiles = AWSConfigParser().profiles(from: config)
        #expect(profiles.count == 1)
        #expect(profiles[0].name == "one")
    }

}
