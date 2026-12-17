/////////////////////////////////////////////////////////////////////////////
//                                                                         //
//             LOBACHEVSKY STATE UNIVERSITY OF NIZHNY NOVGOROD             //
//                                                                         //
//                       Copyright (c) 2026 by UNN.                        //
//                          All Rights Reserved.                           //
//                                                                         //
//  File:      RandomForestMethod.h                                        //
//                                                                         //
//  Назначение: Объявление метода со случайным лесом                      //
//                                                                         //
//  Author(s): Gerasimov A.                                                //
//                                                                         //
/////////////////////////////////////////////////////////////////////////////


/**
\file RandomForestMethod.h

\authors Герасимов А.
\date 2026
\copyright ННГУ им. Н.И. Лобачевского

\brief Объявление класса #Method_RandomForest

\details Алгоритм глобального поиска со случайным лесом
*/


#ifndef __RANDOM_FOREST_METHOD_H__
#define __RANDOM_FOREST_METHOD_H__

#include "Method.h"
#include "RandomForest.h"


/**
Алгоритм глобального поиска со случайным лесом.

Лес обучается по допустимым точкам и выбирает точки для локального поиска.
Лучшая найденная точка добавляется в поисковую информацию.
*/
class Method_RandomForest : public Method
{
protected:
  /// Максимальное число точек для обучения
  static constexpr int MaxTrainSamples = 10000;
  /// Число узлов сетки для расчета шага соседних точек
  static constexpr int GridResolution = 15;
  /// Число точек для проверки на локальный минимум
  static constexpr int CandidateCount = 3;
  /// До этой размерности проверяем вершины гиперкуба, выше - соседей вдоль осей
  static constexpr int MaxCornerDimension = 12;
  /// Коэффициент роста периода обучения
  static constexpr double PeriodMultiplier = 1.5;

  /// Модель целевой функции
  RandomForest forest;
  /// Число испытаний между обучениями леса
  double currentPeriod;
  /// Число испытаний при предыдущем обучении
  size_t lastTrainedSize;

  /// Вычислена ли цель в допустимой точке
  virtual bool IsFeasible(Trial* trial);
  /// Обучение леса по допустимым точкам
  virtual void TrainForest();
  /// Значение в точке меньше прогнозов во всех соседних точках
  virtual bool IsPredictedLocalMinimum(Trial* trial);
  /// Обучение леса и локальный поиск из выбранных точек
  virtual void ForestSearch(size_t firstNewTrial);

public:

  Method_RandomForest(Task& _pTask, SearchData& _pData,
    Calculation& _Calculation, IEvolvent& _Evolvent);
  virtual ~Method_RandomForest();

  /** Завершает итерацию и запускает поиск с лесом, если накопилось достаточно испытаний
  */
  virtual void FinalizeIteration();
};

#endif
// - конец файла ----------------------------------------------------------------------------------
