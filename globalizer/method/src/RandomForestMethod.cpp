/////////////////////////////////////////////////////////////////////////////
//                                                                         //
//             LOBACHEVSKY STATE UNIVERSITY OF NIZHNY NOVGOROD             //
//                                                                         //
//                       Copyright (c) 2026 by UNN.                        //
//                          All Rights Reserved.                           //
//                                                                         //
//  File:      RandomForestMethod.cpp                                      //
//                                                                         //
//  Назначение: Реализация метода со случайным лесом                      //
//                                                                         //
//  Author(s): Gerasimov A.                                                //
//                                                                         //
/////////////////////////////////////////////////////////////////////////////

#include "RandomForestMethod.h"
#include "LocalMethod.h"
#include "TrialFactory.h"
#include "Exception.h"
#include "Common.h"

#include <algorithm>
#include <cmath>
#include <vector>


// ------------------------------------------------------------------------------------------------
Method_RandomForest::Method_RandomForest(Task& _pTask, SearchData& _pData,
  Calculation& _Calculation, IEvolvent& _Evolvent) : Method(_pTask, _pData, _Calculation, _Evolvent),
  forest(parameters.RandomForestTreeCount, parameters.RandomForestMaxDepth,
    parameters.RandomForestMinSampleCount, parameters.RandomForestRegressionAccuracy)
{
  if (parameters.RandomForestPeriod <= 0)
  {
    throw EXCEPTION("RandomForestPeriod is out of range");
  }
  // LocalMethod при нулевом числе испытаний возвращает неинициализированную точку
  if (parameters.RandomForestLocalIteration <= 0)
  {
    throw EXCEPTION("RandomForestLocalIteration is out of range");
  }
  currentPeriod = parameters.RandomForestPeriod;
  lastTrainedSize = 0;
}

// ------------------------------------------------------------------------------------------------
Method_RandomForest::~Method_RandomForest()
{}

// ------------------------------------------------------------------------------------------------
bool Method_RandomForest::IsFeasible(Trial* trial)
{
  if (trial == 0 || trial->index != pTask.GetNumOfFunc() - 1)
    return false;
  double value = trial->FuncValues[trial->index];
  return value != MaxDouble && std::isfinite(value);
}

// ------------------------------------------------------------------------------------------------
void Method_RandomForest::TrainForest()
{
  std::vector<Trial*>& trials = pData->GetTrials();
  int n = pTask.GetN();

  std::vector<std::vector<double>> samples;
  std::vector<double> responses;

  // Берем последние допустимые точки для обучения
  for (size_t i = trials.size(); i > 0 && samples.size() < MaxTrainSamples; i--)
  {
    Trial* trial = trials[i - 1];
    if (!IsFeasible(trial))
      continue;
    samples.push_back(std::vector<double>(trial->y, trial->y + n));
    responses.push_back(trial->FuncValues[trial->index]);
  }

  forest.Clear();
  if (samples.size() >= 2)
    forest.Train(samples, responses);
}

// ------------------------------------------------------------------------------------------------
bool Method_RandomForest::IsPredictedLocalMinimum(Trial* trial)
{
  int n = pTask.GetN();
  int continuousCount = pTask.GetNumberOfContinuousVariable();
  const double* a = pTask.GetA();
  const double* b = pTask.GetB();
  double value = trial->FuncValues[trial->index];

  std::vector<double> delta(continuousCount);
  for (int d = 0; d < continuousCount; d++)
    delta[d] = (b[d] - a[d]) / (GridResolution - 1.0);

  std::vector<double> neighbour(trial->y, trial->y + n);

  if (continuousCount <= MaxCornerDimension)
  {
    // Вершины гиперкуба с центром в точке испытания
    long long cornerCount = 1LL << continuousCount;
    for (long long corner = 0; corner < cornerCount; corner++)
    {
      for (int d = 0; d < continuousCount; d++)
      {
        double shift = ((corner >> d) & 1) ? delta[d] : -delta[d];
        neighbour[d] = std::max(a[d], std::min(b[d], trial->y[d] + shift));
      }
      if (value >= forest.Predict(neighbour.data()))
        return false;
    }
  }
  else
  {
    // Соседи вдоль осей координат
    for (int d = 0; d < continuousCount; d++)
    {
      for (int sign = -1; sign <= 1; sign += 2)
      {
        neighbour[d] = std::max(a[d], std::min(b[d], trial->y[d] + sign * delta[d]));
        bool isLess = value < forest.Predict(neighbour.data());
        neighbour[d] = trial->y[d];
        if (!isLess)
          return false;
      }
    }
  }
  return true;
}

// ------------------------------------------------------------------------------------------------
void Method_RandomForest::ForestSearch(size_t firstNewTrial)
{
  TrainForest();
  if (!forest.IsTrained())
    return;

  std::vector<Trial*>& trials = pData->GetTrials();
  int objectiveIndex = pTask.GetNumOfFunc() - 1;

  // Выбираем лучшие точки после предыдущего обучения
  std::vector<Trial*> candidates;
  for (size_t i = firstNewTrial; i < trials.size(); i++)
  {
    if (IsFeasible(trials[i]))
      candidates.push_back(trials[i]);
  }
  size_t candidateCount = std::min<size_t>(CandidateCount, candidates.size());
  std::partial_sort(candidates.begin(), candidates.begin() + candidateCount, candidates.end(),
    [objectiveIndex](Trial* l, Trial* r) { return l->FuncValues[objectiveIndex] < r->FuncValues[objectiveIndex]; });
  candidates.resize(candidateCount);

  double initialStep = 0;
  for (int i = 0; i < pTask.GetN(); i++)
    initialStep += pTask.GetB()[i] - pTask.GetA()[i];
  initialStep /= pTask.GetNumberOfContinuousVariable();

  bool isFoundLocalPoint = false;
  Trial bestLocalPoint;

  for (Trial* candidate : candidates)
  {
    if (!IsPredictedLocalMinimum(candidate))
      continue;

    LocalMethod localMethod(&pTask, *candidate);
    localMethod.SetEps(parameters.LocalVerificationEpsilon);
    // Начальный шаг - 0.07 от средней длины стороны области
    localMethod.SetInitialStep(0.07 * initialStep);
    localMethod.SetMaxTrials(parameters.RandomForestLocalIteration);
    Trial localPoint = localMethod.StartOptimization();

    numberLocalMethodtStart++;
    localPointCount += localMethod.GetTrialsCounter();

    // Локальный метод не улучшил точку - добавлять нечего
    if (!(localPoint.FuncValues[objectiveIndex] < candidate->FuncValues[objectiveIndex]))
      continue;

    if (!isFoundLocalPoint || localPoint.FuncValues[objectiveIndex] < bestLocalPoint.FuncValues[objectiveIndex])
    {
      bestLocalPoint = localPoint;
      isFoundLocalPoint = true;
    }
  }

  if (!isFoundLocalPoint)
    return;

  // Перевычисляем функции в найденной точке по индексной схеме
  Trial* newPoint = TrialFactory::CreateTrial(&bestLocalPoint);
  for (int j = 0; j < pTask.GetNumOfFunc(); j++)
    newPoint->FuncValues[j] = MaxDouble;
  bool isComputable = true;
  for (int j = 0; j < pTask.GetNumOfFunc(); j++)
  {
    newPoint->FuncValues[j] = pTask.CalculateFuncs(newPoint->y, j);
    functionCalculationCount[j]++;
    newPoint->index = j;
    // Тот же признак невычислимости, что и в OMPCalculation
    if (!std::isfinite(newPoint->FuncValues[j]) || newPoint->FuncValues[j] >= 1.7e308)
    {
      isComputable = false;
      break;
    }
    if (j < objectiveIndex && newPoint->FuncValues[j] > 0)
      break;
  }

  // Пропускаем невычислимую точку
  if (!isComputable)
  {
    delete newPoint;
    return;
  }
  newPoint->K = 1;
  newPoint->TypeColor = 3;

  pData->GetTrials().push_back(newPoint);
  InsertLocalPoints(std::vector<Trial*>(1, newPoint));
}

// ------------------------------------------------------------------------------------------------
void Method_RandomForest::FinalizeIteration()
{
  Method::FinalizeIteration();

  if (isStop)
    return;

  size_t trialCount = pData->GetTrials().size();
  if (trialCount - lastTrainedSize >= (size_t)currentPeriod)
  {
    size_t firstNewTrial = lastTrainedSize;
    lastTrainedSize = trialCount;
    currentPeriod *= PeriodMultiplier;

    ForestSearch(firstNewTrial);
  }
}
// - конец файла ----------------------------------------------------------------------------------
