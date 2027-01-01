unit SiteNames;

{ Names and addresses of hosts: FPC's netdb on Unix, which asks the name
  servers itself, and the system's own lookup on Windows, where FPC has no
  netdb.  Only IPv4, as the addresses a request or a link may go to are.

  The byte order is netdb's: ResolveHostByAddr takes an address as
  StrToHostAddr gives it, and what the other two give back is in network
  order, for NetAddrToStr. }

{$mode objfpc}{$H+}

interface

uses
  {$ifdef unix} netdb, {$endif} Sockets;

type
  {$ifdef unix}
  THostAddr = netdb.THostAddr;
  THostEntry = netdb.THostEntry;
  {$else}
  THostAddr = in_addr;
  THostEntry = record
    Name: string;
    Addr: THostAddr;
  end;
  {$endif}

{ The name an address has. }
function ResolveHostByAddr(const Address: THostAddr; out Entry: THostEntry): boolean;
{ The first address of a name. }
function ResolveHostByName(const Name: string; out Entry: THostEntry): boolean;
{ The addresses of a name, as many as fit; how many, 0 or less for none. }
function ResolveName(const Name: string; var Addresses: array of THostAddr): integer;

implementation

{$ifdef unix}

function ResolveHostByAddr(const Address: THostAddr; out Entry: THostEntry): boolean;
begin
  Result := netdb.ResolveHostByAddr(Address, Entry);
end;

function ResolveHostByName(const Name: string; out Entry: THostEntry): boolean;
begin
  Result := netdb.ResolveHostByName(Name, Entry);
end;

function ResolveName(const Name: string; var Addresses: array of THostAddr): integer;
begin
  Result := netdb.ResolveName(Name, Addresses);
end;

{$else}

uses
  WinSock2;

// Windows keeps the answer of these two calls for each thread by itself
function ResolveName(const Name: string; var Addresses: array of THostAddr): integer;
var
  Found: PHostEnt;
begin
  Result := 0;
  if Name = '' then
    Exit;
  Found := gethostbyname(PAnsiChar(Name));
  if (Found = nil) or (Found^.h_addrtype <> WinSock2.AF_INET) or (Found^.h_length <> SizeOf(THostAddr)) then
    Exit;
  while (Result <= High(Addresses)) and (Found^.h_addr_list[Result] <> nil) do
  begin
    Move(Found^.h_addr_list[Result]^, Addresses[Result], SizeOf(THostAddr));
    Inc(Result);
  end;
end;

function ResolveHostByName(const Name: string; out Entry: THostEntry): boolean;
var
  Addresses: array[0..0] of THostAddr;
begin
  Entry := Default(THostEntry);
  Result := ResolveName(Name, Addresses) > 0;
  if Result then
  begin
    Entry.Name := Name;
    Entry.Addr := Addresses[0];
  end;
end;

function ResolveHostByAddr(const Address: THostAddr; out Entry: THostEntry): boolean;
var
  Found: PHostEnt;
  Net: THostAddr;
begin
  Entry := Default(THostEntry);
  Net := HostToNet(Address);
  Found := gethostbyaddr(@Net, SizeOf(Net), WinSock2.AF_INET);
  Result := (Found <> nil) and (Found^.h_name <> nil);
  if Result then
  begin
    Entry.Name := Found^.h_name;
    Entry.Addr := Address;
  end;
end;

{$endif}

end.
