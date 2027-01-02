unit DeskAbout;

{ Help > About: the logo, what the program is, and the server it talks to. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, ButtonPanel;

type
  TAboutForm = class(TForm)
    Logo: TImage;
    NameLabel: TLabel;
    WhatLabel: TLabel;
    ServerLabel: TLabel;
    ButtonPanel1: TButtonPanel;
    procedure FormCreate(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
  end;

procedure ShowAbout(const Server: string);

implementation

uses
  FileInfo, LCLType, DeskView;

{$R *.lfm}

{ The version in the project's options, such as 0.1.0. }
function VersionText: string;
var
  Info: TVersionInfo;
begin
  Info := TVersionInfo.Create;
  try
    Info.Load(HInstance);
    Result := Format('%d.%d.%d', [Info.FixedInfo.FileVersion[0], Info.FixedInfo.FileVersion[1], Info.FixedInfo.FileVersion[2]]);
  finally
    Info.Free;
  end;
end;

procedure TAboutForm.FormCreate(Sender: TObject);
begin
  Logo.Picture.LoadFromResourceName(HInstance, 'LOGO');
  NameLabel.Caption := 'Exedra Desktop ' + VersionText;
  ReadableHints(Self);
end;

procedure TAboutForm.FormKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
begin
  if Key = VK_ESCAPE then
  begin
    ModalResult := mrClose;
    Key := 0;
  end;
end;

procedure ShowAbout(const Server: string);
var
  F: TAboutForm;
begin
  F := TAboutForm.Create(Application);
  try
    if Server <> '' then
      F.ServerLabel.Caption := 'Signed in at ' + Server
    else
      F.ServerLabel.Caption := '';
    F.ShowModal;
  finally
    F.Free;
  end;
end;

end.
