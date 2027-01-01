unit MyIrcCerts;

{ Logging in to an IRC network with a certificate, so that the site never
  has the password of a member's account there.  The member logs in once
  with NickServ; the site makes a certificate for that network and has
  NickServ add it to the account.  From then on it is shown on connecting
  (SASL EXTERNAL).  Its key is in the table, encrypted with a key of the
  site's that is in a file beside the configuration: a copy of the
  database alone is no use to anyone. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils;

type
  { The site's own key cannot be used; its words are for members }
  ESiteKey = class(Exception);

function HasCertificate(NetworkId: integer): boolean;
{ Makes a certificate for a network in place of any it had, and answers its
  fingerprint (SHA-512, as NickServ wants it).  Old is the one before. }
function MakeCertificate(NetworkId: integer; out Old: string): string;
{ Forgets it, and answers the fingerprint it had. }
function DropCertificate(NetworkId: integer): string;

implementation

uses
  {$ifdef unix} BaseUnix, {$endif}
  Classes, DateUtils, base64,
  ClpBigInteger, ClpISecureRandom, ClpSecureRandom, ClpGeneratorUtilities, ClpIAsymmetricCipherKeyPair, ClpIAsymmetricCipherKeyPairGenerator,
  ClpECParameters, ClpIECParameters, ClpSecObjectIdentifiers,
  ClpX509Generators, ClpIX509Generators, ClpX509Asn1Objects, ClpIX509Asn1Objects, ClpIX509Certificate, ClpAsn1SignatureFactory, ClpISignatureFactory,
  ClpPrivateKeyInfoFactory, ClpCipherUtilities, ClpIBufferedCipher, ClpKeyParameter, ClpIKeyParameter, ClpAeadParameters, ClpIAeadParameters,
  ClpDigestUtilities,
  SiteDb, SiteSql, MyIrcLinks;

const
  NonceBytes = 12;

var
  FileLock: TRTLCriticalSection;

function ToBase64(const B: TBytes): string;
var
  S: string;
begin
  SetString(S, PChar(B), Length(B));
  Result := EncodeStringBase64(S);
end;

function FromBase64(const S: string): TBytes;
var
  Raw: string;
begin
  Raw := DecodeStringBase64(S);
  Result := nil;
  SetLength(Result, Length(Raw));
  if Raw <> '' then
    Move(Raw[1], Result[0], Length(Raw));
end;

{ The file's place is for the log, not for members }
procedure NoKey(const Why: string);
begin
  Log(Why);
  raise ESiteKey.Create('The site cannot open its key for IRC logins. Please tell an admin.');
end;

{ The site's own key, made the first time.  Only the program's user can
  read the file. }
function SiteKey(MayMake: boolean): TBytes;
var
  Name: string;
  Handle: THandle;
  Key: TBytes;
  Got: integer;
begin
  Result := nil;
  Name := Config.ReadString('myirc', 'key_file', ExtractFilePath(ExpandFileName(Config.FileName)) + 'myirc.key');
  EnterCriticalSection(FileLock);
  try
    if FileExists(Name) then
    begin
      SetLength(Result, 33);
      Handle := FileOpen(Name, fmOpenRead or fmShareDenyNone);
      if Handle = THandle(-1) then
        NoKey('The key file for My IRC cannot be read: ' + Name);
      try
        Got := FileRead(Handle, Result[0], 33);
      finally
        FileClose(Handle);
      end;
      if Got <> 32 then
        NoKey('The key file for My IRC is damaged: ' + Name);
      SetLength(Result, 32);
      Exit;
    end;
    if not MayMake then
      NoKey('The key file for My IRC is missing: ' + Name);
    // a new key would leave every certificate already made unreadable
    if IntValue('SELECT COUNT(*) FROM irc_logins', []) > 0 then
      NoKey('The key file for My IRC is missing: ' + Name);
    SetLength(Key, 32);
    (TSecureRandom.Create() as ISecureRandom).NextBytes(Key);
    {$ifdef unix}
    Handle := FpOpen(Name, O_WRONLY or O_CREAT or O_EXCL, &600);
    {$else}
    Handle := FileCreate(Name);
    {$endif}
    if Handle = THandle(-1) then
      NoKey('The key file for My IRC cannot be made: ' + Name);
    try
      if FileWrite(Handle, Key[0], 32) <> 32 then
        NoKey('The key file for My IRC cannot be written: ' + Name);
      FileFlush(Handle);
    finally
      FileClose(Handle);
    end;
    Result := Key;
  finally
    LeaveCriticalSection(FileLock);
  end;
end;

{ AES-256-GCM; the network's number is sealed in, so that a row copied to
  another network opens nothing. }
function Crypt(Seal: boolean; const Key, Nonce, Data: TBytes; NetworkId: integer): TBytes;
var
  Cipher: IBufferedCipher;
  Bound: TBytes;
begin
  Bound := TEncoding.ASCII.GetBytes(unicodestring('irc-login-' + IntToStr(NetworkId)));
  Cipher := TCipherUtilities.GetCipher('AES/GCM/NoPadding');
  Cipher.Init(Seal, TAeadParameters.Create(TKeyParameter.Create(Key) as IKeyParameter, 128, Nonce, Bound) as IAeadParameters);
  Result := Cipher.DoFinal(Data);
end;

function Pem(const Name: string; const Der: TBytes): string;
var
  Body: string;
  P: integer;
begin
  Body := ToBase64(Der);
  Result := '-----BEGIN ' + Name + '-----'#10;
  P := 1;
  while P <= Length(Body) do
  begin
    Result := Result + Copy(Body, P, 64) + #10;
    Inc(P, 64);
  end;
  Result := Result + '-----END ' + Name + '-----'#10;
end;

function HexOf(const B: TBytes): string;
var
  I: integer;
begin
  Result := '';
  for I := 0 to High(B) do
    Result := Result + LowerCase(IntToHex(B[I], 2));
end;

function HasCertificate(NetworkId: integer): boolean;
begin
  Result := IntValue('SELECT COUNT(*) FROM irc_logins WHERE network_id = :n', [NetworkId]) > 0;
end;

function MakeCertificate(NetworkId: integer; out Old: string): string;
var
  Random: ISecureRandom;
  Maker: IAsymmetricCipherKeyPairGenerator;
  Pair: IAsymmetricCipherKeyPair;
  Gen: IX509V3CertificateGenerator;
  Subject: IX509Name;
  Certificate: IX509Certificate;
  Der, Secret, Nonce, Key: TBytes;
begin
  Key := SiteKey(True);
  Random := TSecureRandom.Create() as ISecureRandom;
  Maker := TGeneratorUtilities.GetKeyPairGenerator('ECDSA');
  Maker.Init(TECKeyGenerationParameters.Create(TSecObjectIdentifiers.SecP256r1, Random) as IECKeyGenerationParameters);
  Pair := Maker.GenerateKeyPair();
  // it says nothing about the member: the network shows it to no one, but sees it
  Subject := TX509Name.Create('CN=My IRC') as IX509Name;
  Gen := TX509V3CertificateGenerator.Create() as IX509V3CertificateGenerator;
  Gen.SetSerialNumber(TBigInteger.Create(120, Random).Add(TBigInteger.One));
  Gen.SetIssuerDN(Subject);
  Gen.SetSubjectDN(Subject);
  Gen.SetNotBeforeUtc(IncDay(LocalTimeToUniversal(Now), -1));
  Gen.SetNotAfterUtc(IncYear(LocalTimeToUniversal(Now), 20));
  Gen.SetPublicKey(Pair.Public);
  Certificate := Gen.Generate(TAsn1SignatureFactory.Create('SHA256withECDSA', Pair.Private, Random) as ISignatureFactory);
  Der := Certificate.GetEncoded();
  Result := HexOf(TDigestUtilities.CalculateDigest('SHA-512', Der));
  Secret := TEncoding.ASCII.GetBytes(unicodestring(Pem('PRIVATE KEY', TPrivateKeyInfoFactory.CreatePrivateKeyInfo(Pair.Private).GetDerEncoded())));
  SetLength(Nonce, NonceBytes);
  Random.NextBytes(Nonce);
  Secret := Crypt(True, Key, Nonce, Secret, NetworkId);
  Old := DropCertificate(NetworkId);
  Exec('INSERT INTO irc_logins (network_id, certificate, secret, fingerprint) VALUES (:n, :c, :s, :f)',
    [NetworkId, Pem('CERTIFICATE', Der), ToBase64(Nonce) + ':' + ToBase64(Secret), Result]);
end;

function DropCertificate(NetworkId: integer): string;
begin
  Result := '';
  with Query('SELECT fingerprint FROM irc_logins WHERE network_id = :n', [NetworkId]) do
  try
    if not EOF then
      Result := Fields[0].AsString;
  finally
    Free;
  end;
  Exec('DELETE FROM irc_logins WHERE network_id = :n', [NetworkId]);
end;

{ For the connection: the certificate and its key, as PEM }
function ReadCertificate(NetworkId: integer; out Certificate, Key: TBytes): boolean;
var
  Secret: string;
  P: integer;
begin
  Certificate := nil;
  Key := nil;
  Secret := '';
  with Query('SELECT certificate, secret FROM irc_logins WHERE network_id = :n', [NetworkId]) do
  try
    if not EOF then
    begin
      Certificate := TEncoding.ASCII.GetBytes(unicodestring(Fields[0].AsString));
      Secret := Fields[1].AsString;
    end;
  finally
    Free;
  end;
  P := Pos(':', Secret);
  Result := P > 0;
  if Result then
    Key := Crypt(False, SiteKey(False), FromBase64(Copy(Secret, 1, P - 1)), FromBase64(Copy(Secret, P + 1, MaxInt)), NetworkId);
end;

initialization
  InitCriticalSection(FileLock);
  LoginCertificate := @ReadCertificate;
end.
