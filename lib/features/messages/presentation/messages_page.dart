import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/bottom_navigation.dart';

class MessagesPage extends StatelessWidget {
  const MessagesPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        bottomNavigationBar: const JjpBottomNavigation(),
        appBar: AppBar(title: const Text('Mensajes')),
        body: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.forum_outlined,
                        color: AppColors.primary, size: 30),
                    SizedBox(height: 12),
                    Text('Mensajes de obra',
                        style: TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 17)),
                    SizedBox(height: 5),
                    Text(
                        'Este espacio estará disponible para las comunicaciones de tu obra.'),
                  ],
                ),
              ),
              const Spacer(),
              const TextField(
                enabled: false,
                decoration: InputDecoration(
                    hintText: 'Escribe un mensaje',
                    suffixIcon: Icon(Icons.send_outlined)),
              ),
            ],
          ),
        ),
      );
}
