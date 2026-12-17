/////////////////////////////////////////////////////////////////////////////
//                                                                         //
//             LOBACHEVSKY STATE UNIVERSITY OF NIZHNY NOVGOROD             //
//                                                                         //
//                       Copyright (c) 2026 by UNN.                        //
//                          All Rights Reserved.                           //
//                                                                         //
//  File:      RandomForest.h                                              //
//                                                                         //
//  Назначение: Объявление класса случайного леса                         //
//                                                                         //
//  Author(s): Gerasimov A.                                                //
//                                                                         //
/////////////////////////////////////////////////////////////////////////////


/**
\file RandomForest.h

\authors Герасимов А.
\date 2026
\copyright ННГУ им. Н.И. Лобачевского

\brief Объявление класса #RandomForest

\details Регрессионный случайный лес, используемый как модель целевой функции
*/


#ifndef __RANDOM_FOREST_H__
#define __RANDOM_FOREST_H__

#include <vector>
#include <opencv2/core.hpp>
#include <opencv2/ml.hpp>

/** Регрессионный случайный лес на основе OpenCV. */
class RandomForest
{
protected:
  cv::Ptr<cv::ml::RTrees> model;
  int treeCount;
  int maxDepth;
  int minSampleCount;
  double regressionAccuracy;
  int activeVarCount;
  int dimension;
  cv::RNG generator;

public:
  RandomForest(int _treeCount = 10, int _maxDepth = 6, int _minSampleCount = 10,
    double _regressionAccuracy = 0.01, int _activeVarCount = 0, unsigned int seed = 0);

  /// Обучение по точкам одной размерности и значениям функции
  void Train(const std::vector<std::vector<double>>& samples, const std::vector<double>& responses);
  double Predict(const double* x) const;
  bool IsTrained() const;
  void Clear();
};

#endif
