/// La gente de una organización y las invitaciones que nadie aceptó todavía (N-02).
library;

import 'package:football_ai_capture/src/cloud/cloud_failure.dart';

/// Los dos papeles, en las palabras de la app.
String roleName({required bool isOwner}) => isOwner ? 'Dueño' : 'Operador';

class Person {
  const Person({required this.uid, required this.label, required this.isOwner});

  factory Person.fromJson(Object? json) => switch (json) {
    {'uid': final String uid, 'name': final String? name, 'email': final String? email, 'role': final String role} =>
      Person(uid: uid, label: name ?? email ?? 'Sin nombre', isOwner: role == 'owner'),
    _ => throw const CloudFailure.unexpected(),
  };

  final String uid;

  /// Su nombre o, si no lo puso, su correo.
  final String label;
  final bool isOwner;
}

class Invitation {
  const Invitation({required this.id, required this.email, required this.isOwner, this.link = ''});

  factory Invitation.fromJson(Object? json) => switch (json) {
    {'id': final String id, 'email': final String email, 'role': final String role} => Invitation(
      id: id,
      email: email,
      isOwner: role == 'owner',
      link: json['link'] as String? ?? '',
    ),
    _ => throw const CloudFailure.unexpected(),
  };

  final String id;
  final String email;
  final bool isOwner;

  /// Solo viene al crearla: la nube no lo guarda.
  final String link;
}
