unit DeskAccountKeys;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, DeskNet;

{ P-256, SPKI public key, and PKCS#8 private key wrapped as keys.js does. }
procedure NewAccountKeys(const Wrap: TBytes; out PrivateKey: TBytes; out Pub, Wrapped: string);

type
  TAccountKeySetup = class;
  TAccountKeysDone = procedure(Setup: TAccountKeySetup) of object;

  TAccountKeySetup = class(TComponent)
  private
    Target: TApiTarget;
    MemberName, Password: string;
    Done: TAccountKeysDone;
    PrivateKey: TBytes;
    procedure SaltDone(Job: TApiJob);
    procedure KeysDone(Job: TApiJob);
    procedure Finish(const Words: string);
  public
    Error: string;
    destructor Destroy; override;
    procedure Start(const ATarget: TApiTarget; const AName, APassword: string; ADone: TAccountKeysDone);
    function TakeKey: TBytes;
  end;

  TAccountChange = class;
  TAccountChangeDone = procedure(Change: TAccountChange) of object;

  { Another password or email address for an account, shown to be the
    member's own by the current password.  The private key stays the same
    and is wrapped again, so locked conversations stay readable. }
  TAccountChange = class(TComponent)
  private
    Target: TApiTarget;
    MemberName, Current, Password, Email, Wrapped: string;
    Done: TAccountChangeDone;
    PrivateKey: TBytes;
    procedure SaltDone(Job: TApiJob);
    procedure Changed(Job: TApiJob);
    procedure Finish(const Words: string);
  public
    Error: string;
    { The server's words after a changed address. }
    Answer: string;
    { After a changed password: every sign-in ended, and this is the new one. }
    NewToken: string;
    destructor Destroy; override;
    procedure ChangePassword(const ATarget: TApiTarget; const AName, ACurrent, APassword, AWrapped: string; ADone: TAccountChangeDone);
    procedure ChangeEmail(const ATarget: TApiTarget; const AName, ACurrent, AEmail: string; ADone: TAccountChangeDone);
    function TakeKey: TBytes;
  end;

implementation

uses
  base64, fpjson, DeskKeys, ClpGeneratorUtilities, ClpECParameters,
  ClpIECParameters, ClpECNamedCurveTable, ClpSecureRandom, ClpISecureRandom,
  ClpIAsymmetricCipherKeyPair, ClpIAsymmetricCipherKeyPairGenerator,
  ClpPrivateKeyInfoFactory, ClpSubjectPublicKeyInfoFactory;

function Base64Of(const Bytes: TBytes): string;
var
  Raw: rawbytestring;
begin
  SetString(Raw, pansichar(@Bytes[0]), Length(Bytes));
  Result := EncodeStringBase64(Raw);
end;

procedure NewAccountKeys(const Wrap: TBytes; out PrivateKey: TBytes; out Pub, Wrapped: string);
var
  Gen: IAsymmetricCipherKeyPairGenerator;
  Pair: IAsymmetricCipherKeyPair;
  Iv: string;
  Sealed: TBytes;
begin
  Gen := TGeneratorUtilities.GetKeyPairGenerator('ECDH');
  Gen.Init(TECKeyGenerationParameters.Create(TECNamedCurveTable.GetOid('secp256r1'), TSecureRandom.Create() as ISecureRandom) as IECKeyGenerationParameters);
  Pair := Gen.GenerateKeyPair();
  PrivateKey := TPrivateKeyInfoFactory.CreatePrivateKeyInfo(Pair.Private).GetDerEncoded;
  Pub := Base64Of(TSubjectPublicKeyInfoFactory.CreateSubjectPublicKeyInfo(Pair.Public).GetDerEncoded);
  // SealBytes uses a random 12-byte IV, no additional data, and a 128-bit tag.
  Sealed := SealBytes(Wrap, PrivateKey, Iv);
  Wrapped := Iv + '.' + Base64Of(Sealed);
end;

destructor TAccountKeySetup.Destroy;
begin
  ApiCancelReceiver(Self);
  WipeText(Password);
  WipeBytes(PrivateKey);
  inherited Destroy;
end;

procedure TAccountKeySetup.Start(const ATarget: TApiTarget; const AName, APassword: string; ADone: TAccountKeysDone);
begin
  Target := ATarget;
  MemberName := AName;
  Password := APassword;
  Done := ADone;
  ApiGetTargetAsync(Target, '/api/auth-name?' + Query(['name', MemberName]), @SaltDone);
end;

procedure TAccountKeySetup.Finish(const Words: string);
begin
  Error := Words;
  WipeText(Password);
  if Error <> '' then WipeBytes(PrivateKey);
  if Assigned(Done) then Done(Self);
end;

function TAccountKeySetup.TakeKey: TBytes;
begin
  Result := PrivateKey;
  PrivateKey := nil;
end;

procedure TAccountKeySetup.SaltDone(Job: TApiJob);
var
  Auth, Pub, Wrapped: string;
  Wrap: TBytes;
  Answer: TJSONObject;
begin
  try
    try
      if Length(UTF8Decode(Password)) < 8 then
        raise Exception.Create('A password needs 8 characters or more.');
      Answer := Job.ObjectJSON;
      try
        PasswordKeys(Answer.Get('name', MemberName), Password, Auth, Wrap);
      finally
        Answer.Free;
      end;
      NewAccountKeys(Wrap, PrivateKey, Pub, Wrapped);
      ApiPostTargetAsync(Target, '/api/keys', ['name', MemberName, 'auth', Auth, 'pub', Pub, 'wrapped', Wrapped], @KeysDone);
    except
      on E: Exception do Finish(E.Message);
    end;
  finally
    WipeText(Password);
    WipeText(Auth);
    WipeBytes(Wrap);
  end;
end;

procedure TAccountKeySetup.KeysDone(Job: TApiJob);
begin
  Finish(Job.Error);
end;

destructor TAccountChange.Destroy;
begin
  ApiCancelReceiver(Self);
  WipeText(Current);
  WipeText(Password);
  WipeBytes(PrivateKey);
  inherited Destroy;
end;

procedure TAccountChange.ChangePassword(const ATarget: TApiTarget; const AName, ACurrent, APassword, AWrapped: string; ADone: TAccountChangeDone);
begin
  Target := ATarget;
  MemberName := AName;
  Current := ACurrent;
  Password := APassword;
  Wrapped := AWrapped;
  Done := ADone;
  ApiGetTargetAsync(Target, '/api/auth-name?' + Query(['name', MemberName]), @SaltDone);
end;

procedure TAccountChange.ChangeEmail(const ATarget: TApiTarget; const AName, ACurrent, AEmail: string; ADone: TAccountChangeDone);
begin
  Target := ATarget;
  MemberName := AName;
  Current := ACurrent;
  Email := AEmail;
  Done := ADone;
  ApiGetTargetAsync(Target, '/api/auth-name?' + Query(['name', MemberName]), @SaltDone);
end;

procedure TAccountChange.Finish(const Words: string);
begin
  Error := Words;
  WipeText(Current);
  WipeText(Password);
  if Error <> '' then WipeBytes(PrivateKey);
  if Assigned(Done) then Done(Self);
end;

function TAccountChange.TakeKey: TBytes;
begin
  Result := PrivateKey;
  PrivateKey := nil;
end;

procedure TAccountChange.SaltDone(Job: TApiJob);
var
  Salt, Auth, NewAuth, Pub, Iv: string;
  Wrap, NewWrap, Sealed: TBytes;
  Found: TJSONObject;
begin
  try
    try
      Found := Job.ObjectJSON;
      try
        Salt := Found.Get('name', MemberName);
      finally
        Found.Free;
      end;
      PasswordKeys(Salt, Current, Auth, Wrap);
      if Password = '' then
      begin
        ApiPostTargetAsync(Target, '/api/email', ['email', Email, 'current', Auth], @Changed);
        Exit;
      end;
      Pub := '';
      if Wrapped <> '' then
      try
        PrivateKey := Unwrap(Wrapped, Wrap);
      except
        raise Exception.Create('That is not the password of this account.');
      end;
      PasswordKeys(Salt, Password, NewAuth, NewWrap);
      if Wrapped <> '' then
      begin
        Sealed := SealBytes(NewWrap, PrivateKey, Iv);
        Wrapped := Iv + '.' + Base64Of(Sealed);
      end
      else
        NewAccountKeys(NewWrap, PrivateKey, Pub, Wrapped);
      ApiPostTargetAsync(Target, '/api/password', ['current', Auth, 'auth', NewAuth, 'pub', Pub, 'wrapped', Wrapped, 'app', 'Exedra desktop'], @Changed);
    except
      on E: Exception do Finish(E.Message);
    end;
  finally
    WipeText(Current);
    WipeText(Password);
    WipeText(Auth);
    WipeText(NewAuth);
    WipeBytes(Wrap);
    WipeBytes(NewWrap);
  end;
end;

procedure TAccountChange.Changed(Job: TApiJob);
var
  Found: TJSONObject;
begin
  if Job.Error <> '' then
  begin
    Finish(Job.Error);
    Exit;
  end;
  try
    if PrivateKey = nil then
      Answer := Job.Answer
    else
    begin
      Found := Job.ObjectJSON;
      try
        NewToken := Found.Get('token', '');
      finally
        Found.Free;
      end;
      if NewToken = '' then
        raise Exception.Create('The password is changed. Sign in again with the new one.');
    end;
    Finish('');
  except
    on E: Exception do Finish(E.Message);
  end;
end;

end.
