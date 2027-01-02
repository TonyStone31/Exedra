program exedradesktop;

{ An Exedra chat client: the same conversations as the web page, as a
  native program. }

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}
  cthreads,
  {$ENDIF}
  Interfaces,
  SysUtils,
  Forms,
  Dialogs,
  {$IFDEF HOUSTON}
  DeskUpdate,
  {$ENDIF}
  DeskMain;

  {$R *.res}

begin
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Title := 'Exedra';
  Application.Initialize;
  // wide enough to read a channel's topic in
  cInputQueryEditSizePixels := 520;
  // Keep the settings folder tied to the executable name.
  OnGetApplicationName := nil;
  {$IFDEF HOUSTON}
  // first: after an update it waits until the old copy has saved its settings
  Application.CreateForm(TUpdates, Updates);
  {$ENDIF}
  Application.CreateForm(TMainForm, MainForm);
  Application.Run;
end.
