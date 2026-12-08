"
Proves record mode end-to-end: the VCR forwards to a live local upstream
(an in-image ZnServer), returns the real response to the SUT, captures the
exchange, writes a Servirtium markdown tape on commit, and the same tape
then replays offline. Also covers redaction landing on the written tape.

The upstream returns a fixed body with an explicit Content-Length (Zinc's
default for a String entity), so no chunked framing is involved here.
"
Class {
	#name : 'ServirtiumRecordTest',
	#superclass : 'ServirtiumTestCase',
	#instVars : [
		'upstream',
		'tape',
		'tape2'
	],
	#category : 'Servirtium-Tests',
	#package : 'Servirtium-Tests'
}

{ #category : 'running' }
ServirtiumRecordTest >> setUp [

	super setUp.
	tape := self tempTapePath.
	tape2 := self tempTapePath.
	upstream := ZnServer on: 0.
	upstream
		onRequestRespond: [ :request |
			ZnResponse ok: (ZnEntity text: 'hello-from-upstream') ];
		start.
	"Wait for the listener to bind its dynamic port."
	[ upstream isListening and: [ upstream port > 0 ] ]
		whileFalse: [ (Delay forMilliseconds: 20) wait ]
]

{ #category : 'running' }
ServirtiumRecordTest >> tearDown [

	upstream ifNotNil: [ upstream stop. upstream := nil ].
	{ tape. tape2 } do: [ :each |
		each ifNotNil: [
			| ref |
			ref := each asFileReference.
			ref exists ifTrue: [ ref delete ] ] ].
	super tearDown
]

{ #category : 'helpers' }
ServirtiumRecordTest >> upstreamBase [

	^ 'http://127.0.0.1:' , upstream port asString
]

{ #category : 'tests' }
ServirtiumRecordTest >> testRecordsThenReplaysTheSameInteraction [

	"---- record ----"
	(Servirtium record: tape upstream: self upstreamBase)
		port: 0;
		startThenDo: [ :rec |
			self assert: (ZnClient new get: rec baseUrl , '/greeting') equals: 'hello-from-upstream'.
			rec commit ].
	"commit wrote the tape"
	self assert: tape asFileReference exists description: 'record-mode stop should write the tape'.

	"---- replay (offline) ----"
	(Servirtium playback: tape)
		port: 0;
		startThenDo: [ :play |
			self assert: (ZnClient new get: play baseUrl , '/greeting') equals: 'hello-from-upstream'.
			self assert: play lastKind equals: #ok ]
]

{ #category : 'tests' }
ServirtiumRecordTest >> testAcceptsALicenseNoticePrettyJsonAndHeaderPresets [

	(Servirtium record: tape upstream: self upstreamBase)
		addLicenseNotice: 'test notice';
		prettyJson: 2;
		removeTransportHeaders;
		removeCloudHeaders: 'aws';
		redactCredentials;
		redactCredentialHeader: 'X-Vault-Token';
		port: 0;
		startThenDo: [ :rec | ZnClient new get: rec baseUrl , '/x'. rec commit ].

	self assert: (tape asFileReference contents includesSubstring: '## LICENSE NOTICE')
]

{ #category : 'tests' }
ServirtiumRecordTest >> testRedactsResponseBodyBeforeItLandsOnTheTape [

	upstream onRequestRespond: [ :request |
		ZnResponse ok: (ZnEntity text: 'value=secret-token') ].

	(Servirtium record: tape upstream: self upstreamBase)
		redactField: ServirtiumField responseBody pattern: 'secret-token' replacement: 'REDACTED';
		port: 0;
		startThenDo: [ :rec | ZnClient new get: rec baseUrl , '/x'. rec commit ].

	self assert: (tape asFileReference contents includesSubstring: 'REDACTED').
	self deny: (tape asFileReference contents includesSubstring: 'secret-token')
]

{ #category : 'tests' }
ServirtiumRecordTest >> testAttachesANoteToTheRecordedInteraction [

	(Servirtium record: tape upstream: self upstreamBase)
		noteTitle: 'Why this exists' body: 'documents the call';
		port: 0;
		startThenDo: [ :rec | ZnClient new get: rec baseUrl , '/x'. rec commit ].

	self assert: (tape asFileReference contents includesSubstring: '## [Note] Why this exists:')
]

{ #category : 'tests' }
ServirtiumRecordTest >> testMutationStateDoesNotLeakBetweenFixtures [

	"Fixture A registers a redaction for 'leak'."
	upstream onRequestRespond: [ :request | ZnResponse ok: (ZnEntity text: 'leak') ].
	(Servirtium record: tape upstream: self upstreamBase)
		redactField: ServirtiumField responseBody pattern: 'leak' replacement: 'SCRUBBED';
		port: 0;
		startThenDo: [ :a | ZnClient new get: a baseUrl , '/x'. a commit ].
	self assert: (tape asFileReference contents includesSubstring: 'SCRUBBED').

	"Fixture B registers NO redaction; A's must not leak in."
	(Servirtium record: tape2 upstream: self upstreamBase)
		port: 0;
		startThenDo: [ :b | ZnClient new get: b baseUrl , '/x'. b commit ].
	self assert: (tape2 asFileReference contents includesSubstring: 'leak').
	self deny: (tape2 asFileReference contents includesSubstring: 'SCRUBBED')
]

{ #category : 'tests' }
ServirtiumRecordTest >> testFailIfChangedThrowsWhenAReRecordDrifts [

	"First record creates the tape — no drift, no raise."
	upstream onRequestRespond: [ :request | ZnResponse ok: (ZnEntity text: 'v1') ].
	(Servirtium record: tape upstream: self upstreamBase)
		failIfChanged;
		port: 0;
		startThenDo: [ :first | ZnClient new get: first baseUrl , '/x'. first commit ].
	self assert: tape asFileReference exists.

	"Re-record with a changed upstream — commit must raise, while still
	 writing the new tape for git diff."
	upstream onRequestRespond: [ :request | ZnResponse ok: (ZnEntity text: 'v2-changed') ].
	[
		| second |
		second := (Servirtium record: tape upstream: self upstreamBase) failIfChanged; port: 0; start.
		ZnClient new get: second baseUrl , '/x'.
		self should: [ second commit ] raise: ServirtiumError ]
		value.
	self assert: (tape asFileReference contents includesSubstring: 'v2-changed')
]


{ #category : 'tests' }
ServirtiumRecordTest >> testStructuredRedactionHelpers [
    | observed rec client bytes |
    upstream onRequestRespond: [ :request |
        observed := request.
        ZnResponse ok: (ZnEntity text: 'upstream-ok') ].
    rec := (Servirtium record: tape upstream: self upstreamBase)
        redactHeader: 'Authorization';
        redactQueryParam: 'password';
        redactJsonField: 'secretKey';
        start.
    [ client := ZnClient new.
      client url: rec baseUrl , '/ok?password=query-secret&keep=visible';
        headerAt: 'Authorization' put: 'Bearer header-secret';
        entity: (ZnEntity json: '{ "secretKey": "json-secret", "keep": "visible" }');
        post.
      self assert: observed entity contents equals: '{ "secretKey": "json-secret", "keep": "visible" }'.
      self assert: (observed headers at: 'Authorization') equals: 'Bearer header-secret'.
      self assert: (observed uri queryAt: 'password') equals: 'query-secret'.
      self assert: rec lastKind equals: #ok.
      rec commit
    ] ensure: [ rec stop ].
    bytes := tape asFileReference contents.
    self deny: (bytes includesSubstring: '-secret').
    self assert: (bytes includesSubstring: 'Authorization: [REDACTED]').
    self assert: (bytes includesSubstring: 'password=%5BREDACTED%5D&keep=visible').
    self assert: (bytes includesSubstring: '"secretKey": "[REDACTED]"').
    self assert: (bytes includesSubstring: '"keep": "visible"')
]

{ #category : 'tests' }
ServirtiumRecordTest >> testNamedSecretsRoundTrip [
    | rec replay count owner calls send bytes |
    count := 0. calls := 0. owner := Processor activeProcess.
    upstream onRequestRespond: [ :request |
        calls := calls + 1.
        ZnResponse ok: (ZnEntity json: request entity contents) ].
    rec := (Servirtium record: tape upstream: self upstreamBase)
        secretRedactor: [ :key :request |
            self assert: Processor activeProcess identicalTo: owner.
            key = 'password' ifTrue: [
                count := count + 1.
                self assert: request fieldPath notEmpty.
                (request path includesSubstring: '/billing/')
                    ifTrue: [ 'BILLING_PASSWORD' ] ifFalse: [ 'ACCOUNTS_PASSWORD' ] ] ifFalse: [ nil ] ];
        start.
    send := [ :server |
        #('accounts' 'billing') do: [ :service | | password client |
            password := service = 'billing' ifTrue: [ 'other' ] ifFalse: [ 'qwerty' ].
            client := ZnClient new.
            client url: server baseUrl , '/' , service , '/login?password=' , password;
                entity: (ZnEntity json: '{ "password": "' , password , '", "safe": 1 }'); post.
            self assert: client contents equals: '{ "password": "' , password , '", "safe": 1 }' ] ].
    [ send value: rec. self assert: count equals: 0. rec commit ] ensure: [ rec stop ].
    self assert: count equals: 6.
    bytes := tape asFileReference contents.
    self deny: (bytes includesSubstring: 'qwerty'). self deny: (bytes includesSubstring: 'other').
    self assert: (bytes includesSubstring: 'BILLING_PASSWORD').
    replay := (Servirtium playback: tape) secretResolver: [ :token |
        self assert: Processor activeProcess identicalTo: owner.
        token = 'BILLING_PASSWORD' ifTrue: [ 'other' ] ifFalse: [ 'qwerty' ] ]; start.
    [ send value: replay. replay assertNoMismatches ] ensure: [ replay stop ].
    self assert: calls equals: 2.
    self assert: tape asFileReference contents equals: bytes
]

{ #category : 'helpers' }
ServirtiumRecordTest >> startJsonUpstream: aJsonString [
	"A throwaway upstream answering every request with aJsonString as
	 application/json."

	| server |
	server := ZnServer on: 0.
	server
		onRequestRespond: [ :request | ZnResponse ok: (ZnEntity json: aJsonString) ];
		start.
	[ server isListening and: [ server port > 0 ] ]
		whileFalse: [ (Delay forMilliseconds: 20) wait ].
	^ server
]

{ #category : 'tests' }
ServirtiumRecordTest >> testSortJsonKeysWithPrettyJsonWritesSortedPrettyJson [

	| json jsonUpstream expected |
	json := '{"b":1,"a":{"z":2,"y":3}}'.
	jsonUpstream := self startJsonUpstream: json.
	[
		(Servirtium record: tape upstream: 'http://127.0.0.1:' , jsonUpstream port asString)
			sortJsonKeys;
			prettyJson: 2;
			port: 0;
			startThenDo: [ :rec |
				self assert: rec sortJsonKeysEnabled.
				self assert: (ZnClient new get: rec baseUrl , '/data') equals: json.
				rec commit ].
		expected := '"a": {' , String lf , '    "y": 3,' , String lf , '    "z": 2' , String lf , '  },' , String lf , '  "b": 1'.
		self assert: (tape asFileReference contents includesSubstring: expected) ]
		ensure: [ jsonUpstream stop ]
]

{ #category : 'tests' }
ServirtiumRecordTest >> testSortJsonKeysWithoutPrettyJsonIsRefusedWhenTheTapeIsWritten [

	| jsonUpstream |
	jsonUpstream := self startJsonUpstream: '{"b":1,"a":2}'.
	[
		self
			should: [
				(Servirtium record: tape upstream: 'http://127.0.0.1:' , jsonUpstream port asString)
					sortJsonKeys;
					port: 0;
					startThenDo: [ :rec | ZnClient new get: rec baseUrl , '/data'. rec commit ] ]
			raise: ServirtiumError
			withExceptionDo: [ :e |
				self assert: (e messageText includesSubstring: 'sort_json_keys needs pretty_json') ] ]
		ensure: [ jsonUpstream stop ]
]

{ #category : 'tests' }
ServirtiumRecordTest >> testARecordServerRefusesAPlaybackRange [

	(Servirtium record: tape upstream: self upstreamBase)
		port: 0;
		startThenDo: [ :rec |
			self should: [ rec setPlaybackRangeFrom: 0 to: -1 ] raise: ServirtiumError.
			rec discard ]
]

{ #category : 'support' }
ServirtiumRecordTest >> origin: aMode in: aDirectory url: aBaseUrl [
	"Run origin_fixture <mode> <dir> [<url>]; fail unless it exits 0; answer its output."

	| tool out status text |
	tool := (self tapesDir asFileReference parent parent parent parent / 'target' / 'test-tools' / 'origin_fixture') fullName.
	out := self tempTapePath , '.out'.
	status := LibC system: '''' , tool , ''' ' , aMode , ' ''' , aDirectory , '''' , (aBaseUrl ifNil: [ '' ] ifNotNil: [ :u | ' ''' , u , '''' ]) , ' >''' , out , ''' 2>&1'.
	text := out asFileReference exists ifTrue: [ out asFileReference contents ] ifFalse: [ '' ].
	out asFileReference ensureDelete.
	self assert: status = 0 description: 'origin_fixture ' , aMode , ' failed: ' , text.
	^ text trimBoth
]

{ #category : 'tests' }
ServirtiumRecordTest >> testRewriteUpstreamBaseKeepsTheClientOnTheVcr [

	| directory originTape origin |
	directory := (FileLocator temp / ('vcr-origin-pharo-' , UUID new asString)) ensureCreateDirectory; yourself.
	originTape := (directory / 'tape.md') fullName.
	[ origin := self origin: 'start' in: directory fullName url: nil.
	  (Servirtium record: originTape upstream: origin)
		rewriteUpstreamBase;
		port: 0;
		startThenDo: [ :rec |
			self origin: 'drive' in: directory fullName url: rec baseUrl.
			self assert: rec lastKind equals: #ok.
			rec commit ].
	  self origin: 'check' in: directory fullName url: nil.
	  (Servirtium playback: originTape)
		port: 0;
		startThenDo: [ :play |
			self origin: 'replay' in: directory fullName url: play baseUrl.
			self assert: play lastKind equals: #ok ] ]
		ensure: [ directory ensureDeleteAll ]
]

{ #category : 'tests' }
ServirtiumRecordTest >> testStoppingARecordingWithoutCommitWritesNothingAndRaises [

	| rec |
	rec := (Servirtium record: tape upstream: self upstreamBase) port: 0; start.
	self
		should: [ rec stop ]
		raise: ServirtiumError
		withExceptionDo: [ :e | self assert: (e messageText includesSubstring: 'without commit or discard') ].
	self deny: tape asFileReference exists
]
